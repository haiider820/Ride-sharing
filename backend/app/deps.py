"""Shared dependencies: current user, profile gate, serializers.

Phone masking rule (enforced here, not in the client): a phone number is
shown in full only to its owner and to an accepted travel companion;
everyone else sees the masked form.
"""
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from .database import get_db
from .models import RideRequest, User
from .schemas import UserOut
from .security import decode_token, mask_phone

_bearer = HTTPBearer(auto_error=False)


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    db: Session = Depends(get_db),
) -> User:
    if credentials is None:
        raise HTTPException(status_code=401, detail="Not signed in.")
    user_id = decode_token(credentials.credentials)
    if user_id is None:
        raise HTTPException(status_code=401, detail="Invalid or expired token.")
    user = db.query(User).get(user_id)
    if user is None:
        raise HTTPException(status_code=401, detail="User not found.")
    return user


def require_profile_complete(user: User = Depends(get_current_user)) -> User:
    if not user.profile_complete:
        raise HTTPException(
            status_code=403,
            detail="Complete your profile (name, photo, phone verified) first.",
        )
    return user


def is_accepted_companion(db: Session, a_id: str, b_id: str) -> bool:
    """True when an accepted request links the two users on any status."""
    from .models import RideStatus

    return (
        db.query(RideRequest)
        .join(RideStatus, RideStatus.id == RideRequest.ride_status_id)
        .filter(
            RideRequest.status == "accepted",
            (
                (RideRequest.requester_id == a_id) & (RideStatus.user_id == b_id)
            )
            | (
                (RideRequest.requester_id == b_id) & (RideStatus.user_id == a_id)
            ),
        )
        .first()
        is not None
    )


def user_out(user: User, viewer_id: str | None, db: Session) -> UserOut:
    show_full_phone = (
        viewer_id is not None
        and (viewer_id == user.id or is_accepted_companion(db, viewer_id, user.id))
    )
    return UserOut(
        id=user.id,
        name=user.name,
        photo_url=user.photo_url,
        phone=user.phone if show_full_phone else mask_phone(user.phone),
        city=user.city,
        bio=user.bio,
        is_verified=user.is_verified,
        is_phone_verified=user.is_phone_verified,
        is_profile_complete=user.profile_complete,
        rating=user.rating,
        rating_count=user.rating_count,
        trip_count=user.trip_count,
        created_at=user.created_at,
    )


def blocked_ids_for(db: Session, user_id: str) -> set[str]:
    """Ids blocked in either direction for this user."""
    from .models import Block

    out: set[str] = set()
    for b in db.query(Block).filter(
        (Block.blocker_id == user_id) | (Block.blocked_id == user_id)
    ):
        out.add(b.blocker_id)
        out.add(b.blocked_id)
    out.discard(user_id)
    return out
