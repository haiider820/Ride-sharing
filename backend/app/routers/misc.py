"""Reviews, reports, blocks, device tokens, user profiles."""
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import get_current_user, user_out
from ..models import Block, DeviceToken, Report, Review, RideRequest, RideStatus, User
from ..schemas import (
    BlockIn,
    DeviceTokenIn,
    ReportIn,
    ReviewIn,
    ReviewOut,
    UserOut,
)
from ..security import sanitise_free_text

router = APIRouter(tags=["misc"])


@router.get("/users/{user_id}", response_model=UserOut)
def get_user(
    user_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    target = db.query(User).get(user_id)
    if target is None:
        raise HTTPException(status_code=404, detail="User not found.")
    return user_out(target, user.id, db)


@router.post("/reviews", response_model=ReviewOut, status_code=201)
def submit_review(
    payload: ReviewIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    status = db.query(RideStatus).get(payload.ride_status_id)
    if status is None:
        raise HTTPException(status_code=404, detail="Ride not found.")
    involved = status.user_id == user.id or (
        db.query(RideRequest)
        .filter(
            RideRequest.ride_status_id == status.id,
            RideRequest.status == "accepted",
            RideRequest.requester_id == user.id,
        )
        .first()
        is not None
    )
    if not involved:
        raise HTTPException(
            status_code=403, detail="You can only review a trip you were part of."
        )
    existing = (
        db.query(Review)
        .filter(
            Review.ride_status_id == status.id,
            Review.from_user_id == user.id,
        )
        .first()
    )
    if existing is not None:
        raise HTTPException(status_code=400, detail="You have already reviewed this trip.")
    review = Review(
        ride_status_id=status.id,
        from_user_id=user.id,
        to_user_id=payload.to_user_id,
        rating=payload.rating,
        comment=sanitise_free_text(payload.comment),
    )
    db.add(review)
    target = db.query(User).get(payload.to_user_id)
    if target is not None:
        avg, count = (
            db.query(func.avg(Review.rating), func.count(Review.id))
            .filter(Review.to_user_id == target.id)
            .first()
        )
        target.rating = round(float(avg or 0), 1)
        target.rating_count = int(count or 0) + 1
    db.commit()
    db.refresh(review)
    return ReviewOut(
        id=review.id,
        ride_status_id=review.ride_status_id,
        from_user_id=review.from_user_id,
        to_user_id=review.to_user_id,
        rating=review.rating,
        comment=review.comment,
        created_at=review.created_at,
    )


@router.get("/users/{user_id}/reviews", response_model=list[ReviewOut])
def reviews_for_user(
    user_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    reviews = (
        db.query(Review)
        .filter(Review.to_user_id == user_id)
        .order_by(Review.created_at.desc())
        .all()
    )
    return [
        ReviewOut(
            id=r.id,
            ride_status_id=r.ride_status_id,
            from_user_id=r.from_user_id,
            to_user_id=r.to_user_id,
            rating=r.rating,
            comment=r.comment,
            created_at=r.created_at,
        )
        for r in reviews
    ]


@router.post("/reports", status_code=201)
def report_user(
    payload: ReportIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if payload.reported_user_id == user.id:
        raise HTTPException(status_code=400, detail="You cannot report yourself.")
    db.add(
        Report(
            reporter_id=user.id,
            reported_user_id=payload.reported_user_id,
            ride_status_id=payload.ride_status_id,
            reason=payload.reason,
            details=sanitise_free_text(payload.details),
        )
    )
    if payload.block:
        db.merge(Block(blocker_id=user.id, blocked_id=payload.reported_user_id))
    db.commit()
    return {"message": "Report sent."}


@router.post("/blocks", status_code=201)
def block_user(
    payload: BlockIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if payload.blocked_id == user.id:
        raise HTTPException(status_code=400, detail="You cannot block yourself.")
    db.merge(Block(blocker_id=user.id, blocked_id=payload.blocked_id))
    db.commit()
    return {"message": "User blocked."}


@router.delete("/blocks/{blocked_id}")
def unblock_user(
    blocked_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    db.query(Block).filter(
        Block.blocker_id == user.id, Block.blocked_id == blocked_id
    ).delete()
    db.commit()
    return {"message": "User unblocked."}


@router.get("/me/blocked", response_model=list[str])
def my_blocked(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return [
        b.blocked_id
        for b in db.query(Block).filter(Block.blocker_id == user.id)
    ]


@router.post("/devices/register-token", status_code=201)
def register_device_token(
    payload: DeviceTokenIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """FCM token registration (push only). One row per token."""
    db.merge(DeviceToken(user_id=user.id, token=payload.token, platform=payload.platform))
    db.commit()
    return {"message": "Token registered."}
