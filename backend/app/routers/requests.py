"""Ride requests: request -> accept/decline -> chat opens.

Server-side enforcement:
- POST requires a complete profile.
- Package requests require the poster's acceptsPackage and a contents
  declaration (no cash, no valuables, no illegal/prohibited items).
- A request is readable only by the poster and the requester.
- Only the poster answers, only while pending, only while spots remain.
- Accepting creates the chat (server-side) and an FCM push.
"""
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import get_current_user, require_profile_complete, user_out
from ..models import Chat, DeviceToken, RideRequest, RideStatus, User
from ..notify import send_push
from ..schemas import RideRequestIn, RideRequestOut
from ..security import sanitise_free_text
from .statuses import _out as status_out

router = APIRouter(tags=["requests"])


def _request_out(
    req: RideRequest, viewer_id: str, db: Session
) -> RideRequestOut:
    requester = db.query(User).get(req.requester_id)
    status = db.query(RideStatus).get(req.ride_status_id)
    return RideRequestOut(
        id=req.id,
        ride_status_id=req.ride_status_id,
        requester_id=req.requester_id,
        request_type=req.request_type,
        message=req.message,
        package_description=req.package_description,
        package_size=req.package_size,
        package_weight=req.package_weight,
        dropoff_contact=req.dropoff_contact,
        status=req.status,
        created_at=req.created_at,
        requester=user_out(requester, viewer_id, db) if requester else None,
        ride_status=status_out(status, viewer_id, db) if status else None,
    )


def _poster_of(db: Session, req: RideRequest) -> User | None:
    status = db.query(RideStatus).get(req.ride_status_id)
    return db.query(User).get(status.user_id) if status else None


def _tokens_for(db: Session, user_id: str) -> list[str]:
    return [t.token for t in db.query(DeviceToken).filter(DeviceToken.user_id == user_id)]


@router.post("/statuses/{status_id}/requests", response_model=RideRequestOut, status_code=201)
def create_request(
    status_id: str,
    payload: RideRequestIn,
    user: User = Depends(require_profile_complete),
    db: Session = Depends(get_db),
):
    status = db.query(RideStatus).get(status_id)
    if status is None:
        raise HTTPException(status_code=404, detail="Status not found.")
    if status.user_id == user.id:
        raise HTTPException(status_code=400, detail="You cannot request your own status.")
    if status.effective_status() != "active":
        raise HTTPException(status_code=400, detail="This status is no longer open.")
    if status.spots_left <= 0:
        raise HTTPException(status_code=400, detail="No spots left on this status.")
    # Rate limit: max 5 requests/hour per user.
    hour_ago = datetime.utcnow() - timedelta(hours=1)
    count = (
        db.query(RideRequest)
        .filter(RideRequest.requester_id == user.id, RideRequest.created_at >= hour_ago)
        .count()
    )
    if count >= 5:
        raise HTTPException(
            status_code=429, detail="Too many requests. You can send 5 requests per hour."
        )
    existing = (
        db.query(RideRequest)
        .filter(
            RideRequest.ride_status_id == status_id,
            RideRequest.requester_id == user.id,
            RideRequest.status == "pending",
        )
        .first()
    )
    if existing is not None:
        raise HTTPException(status_code=400, detail="You already have a pending request here.")
    if payload.request_type == "package":
        if not status.accepts_package:
            raise HTTPException(
                status_code=400,
                detail="This poster is not carrying packages on this trip.",
            )
        if not payload.contents_declared:
            raise HTTPException(
                status_code=400,
                detail="Declare the package contents first (no cash, no valuables, nothing illegal).",
            )
        if not (payload.package_description or "").strip():
            raise HTTPException(status_code=400, detail="Describe the package.")
        if payload.package_size is None:
            raise HTTPException(status_code=400, detail="Choose the package size.")
        if payload.package_weight is None or not 0.1 <= payload.package_weight <= 30:
            raise HTTPException(
                status_code=400, detail="Package weight must be 0.1–30 kg."
            )
    req = RideRequest(
        ride_status_id=status_id,
        requester_id=user.id,
        request_type=payload.request_type,
        message=sanitise_free_text(payload.message, 200),
        package_description=sanitise_free_text(payload.package_description or "", 120)
        if payload.package_description
        else None,
        package_size=payload.package_size,
        package_weight=payload.package_weight,
        dropoff_contact=sanitise_free_text(payload.dropoff_contact or "", 60)
        if payload.dropoff_contact
        else None,
    )
    db.add(req)
    db.commit()
    db.refresh(req)
    poster = db.query(User).get(status.user_id)
    if poster is not None:
        send_push(
            poster.id,
            "New ride request",
            f"{user.name} wants to join your trip to {status.destination_text}.",
            _tokens_for(db, poster.id),
        )
    return _request_out(req, user.id, db)


@router.get("/requests/incoming", response_model=list[RideRequestOut])
def incoming_requests(
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    mine = [s.id for s in db.query(RideStatus).filter(RideStatus.user_id == user.id)]
    reqs = (
        db.query(RideRequest)
        .filter(RideRequest.ride_status_id.in_(mine))
        .order_by(RideRequest.created_at.desc())
        .all()
    )
    return [_request_out(r, user.id, db) for r in reqs]


@router.get("/requests/sent", response_model=list[RideRequestOut])
def sent_requests(
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    reqs = (
        db.query(RideRequest)
        .filter(RideRequest.requester_id == user.id)
        .order_by(RideRequest.created_at.desc())
        .all()
    )
    return [_request_out(r, user.id, db) for r in reqs]


@router.get("/requests/{request_id}", response_model=RideRequestOut)
def get_request(
    request_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    req = db.query(RideRequest).get(request_id)
    if req is None:
        raise HTTPException(status_code=404, detail="Request not found.")
    poster = _poster_of(db, req)
    if user.id != req.requester_id and (poster is None or poster.id != user.id):
        raise HTTPException(status_code=403, detail="Not your request.")
    return _request_out(req, user.id, db)


def _answer(request_id: str, accept: bool, user: User, db: Session):
    req = db.query(RideRequest).get(request_id)
    if req is None:
        raise HTTPException(status_code=404, detail="Request not found.")
    status = db.query(RideStatus).get(req.ride_status_id)
    if status is None or status.user_id != user.id:
        raise HTTPException(status_code=403, detail="Only the poster can answer a request.")
    if req.status != "pending":
        raise HTTPException(status_code=400, detail="This request has already been answered.")
    if accept:
        if status.effective_status() != "active":
            raise HTTPException(status_code=400, detail="This status is no longer open.")
        if status.spots_left <= 0:
            raise HTTPException(status_code=400, detail="No spots left on this status.")
        status.companions_accepted += 1
        status.status = "full" if status.spots_left <= 0 else "matched"
        req.status = "accepted"
        # Chat is created server-side on acceptance — never by clients.
        chat = Chat(
            ride_status_id=status.id,
            participant_a=status.user_id,
            participant_b=req.requester_id,
        )
        db.add(chat)
    else:
        req.status = "declined"
    db.commit()
    db.refresh(req)
    requester = db.query(User).get(req.requester_id)
    if requester is not None:
        verb = "accepted" if accept else "declined"
        send_push(
            requester.id,
            f"Request {verb}",
            f"{user.name} {verb} your request to {status.destination_text}.",
            _tokens_for(db, requester.id),
        )
    return _request_out(req, user.id, db)


@router.post("/requests/{request_id}/accept", response_model=RideRequestOut)
def accept_request(
    request_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return _answer(request_id, True, user, db)


@router.post("/requests/{request_id}/decline", response_model=RideRequestOut)
def decline_request(
    request_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return _answer(request_id, False, user, db)
