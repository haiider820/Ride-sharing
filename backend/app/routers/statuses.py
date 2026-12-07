"""Ride statuses + feed. Server-side enforcement:

- POST /statuses requires a complete profile (never trust the client).
- Feed shows general areas only; geo is coarse; blocked users filtered.
- Statuses auto-expire after departure (lazy on read + /jobs/expire).
"""
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import blocked_ids_for, get_current_user, require_profile_complete, user_out
from ..models import RideStatus, User
from ..schemas import RideStatusIn, RideStatusOut
from ..security import sanitise_free_text

router = APIRouter(tags=["statuses"])


def _out(status: RideStatus, viewer_id: str | None, db: Session) -> RideStatusOut:
    poster = db.query(User).get(status.user_id)
    return RideStatusOut(
        id=status.id,
        user_id=status.user_id,
        origin_text=status.origin_text,
        destination_text=status.destination_text,
        departure_time=status.departure_time,
        notes=status.notes,
        companion_limit=status.companion_limit,
        companions_accepted=status.companions_accepted,
        spots_left=status.spots_left,
        gender_preference=status.gender_preference,
        has_vehicle=status.has_vehicle,
        vehicle_details=status.vehicle_details,
        fare_split=status.fare_split,
        accepts_package=status.accepts_package,
        package_terms=status.package_terms,
        post_type=status.post_type,
        tags=[t for t in status.tags.split(",") if t] if status.tags else [],
        status=status.effective_status(),
        created_at=status.created_at,
        poster=user_out(poster, viewer_id, db) if poster else None,
    )


def expire_stale(db: Session) -> int:
    """Mark past-departure active statuses expired. Returns the count."""
    now = datetime.utcnow()
    stale = (
        db.query(RideStatus)
        .filter(RideStatus.status == "active", RideStatus.departure_time < now)
        .all()
    )
    for s in stale:
        s.status = "expired"
    db.commit()
    return len(stale)


@router.get("/feed", response_model=list[RideStatusOut])
def feed(
    destination: str | None = Query(default=None),
    origin: str | None = Query(default=None),
    date_from: datetime | None = Query(default=None),
    date_to: datetime | None = Query(default=None),
    package_ok_only: bool = Query(default=False),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    expire_stale(db)
    blocked = blocked_ids_for(db, user.id)
    query = db.query(RideStatus).filter(RideStatus.status == "active")
    if destination:
        query = query.filter(RideStatus.destination_text.ilike(f"%{destination}%"))
    if origin:
        query = query.filter(RideStatus.origin_text.ilike(f"%{origin}%"))
    if date_from:
        query = query.filter(RideStatus.departure_time >= date_from)
    if date_to:
        query = query.filter(RideStatus.departure_time <= date_to)
    if package_ok_only:
        query = query.filter(RideStatus.accepts_package == True)  # noqa: E712
    statuses = query.order_by(RideStatus.departure_time).all()
    return [
        _out(s, user.id, db)
        for s in statuses
        if s.user_id not in blocked and s.effective_status() == "active"
    ]


@router.post("/statuses", response_model=RideStatusOut, status_code=201)
def create_status(
    payload: RideStatusIn,
    user: User = Depends(require_profile_complete),
    db: Session = Depends(get_db),
):
    # Rate limit: max 3 statuses/day per user.
    today_start = datetime.utcnow().replace(hour=0, minute=0, second=0, microsecond=0)
    count = (
        db.query(RideStatus)
        .filter(RideStatus.user_id == user.id, RideStatus.created_at >= today_start)
        .count()
    )
    if count >= 3:
        raise HTTPException(
            status_code=429, detail="You have posted 3 statuses today."
        )
    status = RideStatus(
        user_id=user.id,
        origin_text=payload.origin_text,
        destination_text=payload.destination_text,
        departure_time=payload.departure_time,
        notes=sanitise_free_text(payload.notes),
        companion_limit=payload.companion_limit,
        gender_preference=payload.gender_preference,
        has_vehicle=payload.has_vehicle,
        vehicle_details=payload.vehicle_details,
        fare_split=payload.fare_split,
        accepts_package=payload.accepts_package,
        package_terms=sanitise_free_text(payload.package_terms, 200),
        tags=",".join(payload.tags[:10]),
    )
    db.add(status)
    db.commit()
    db.refresh(status)
    return _out(status, user.id, db)


@router.get("/statuses/{status_id}", response_model=RideStatusOut)
def get_status(
    status_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    status = db.query(RideStatus).get(status_id)
    if status is None:
        raise HTTPException(status_code=404, detail="Status not found.")
    if status.user_id in blocked_ids_for(db, user.id):
        raise HTTPException(status_code=404, detail="Status not found.")
    return _out(status, user.id, db)


@router.patch("/statuses/{status_id}", response_model=RideStatusOut)
def update_status(
    status_id: str,
    payload: RideStatusIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    status = db.query(RideStatus).get(status_id)
    if status is None:
        raise HTTPException(status_code=404, detail="Status not found.")
    if status.user_id != user.id:
        raise HTTPException(status_code=403, detail="Only the poster can edit a status.")
    if status.status != "active":
        raise HTTPException(status_code=400, detail="Only a live status can be edited.")
    if payload.companion_limit < status.companions_accepted:
        raise HTTPException(
            status_code=400,
            detail="Limit cannot go below companions already accepted.",
        )
    status.origin_text = payload.origin_text
    status.destination_text = payload.destination_text
    status.departure_time = payload.departure_time
    status.notes = sanitise_free_text(payload.notes)
    status.companion_limit = payload.companion_limit
    status.gender_preference = payload.gender_preference
    status.has_vehicle = payload.has_vehicle
    status.vehicle_details = payload.vehicle_details
    status.fare_split = payload.fare_split
    status.accepts_package = payload.accepts_package
    status.package_terms = sanitise_free_text(payload.package_terms, 200)
    status.tags = ",".join(payload.tags[:10])
    db.commit()
    db.refresh(status)
    return _out(status, user.id, db)


@router.delete("/statuses/{status_id}")
def cancel_status(
    status_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    status = db.query(RideStatus).get(status_id)
    if status is None:
        raise HTTPException(status_code=404, detail="Status not found.")
    if status.user_id != user.id:
        raise HTTPException(status_code=403, detail="Only the poster can cancel a status.")
    status.status = "cancelled"
    db.commit()
    return {"message": "Status cancelled."}


@router.post("/jobs/expire-statuses")
def run_expiry_job(
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Expiry job endpoint (call from a cron every 15 min). The feed also
    expires lazily, so a stale status can never show as live."""
    count = expire_stale(db)
    return {"expired": count}


@router.get("/me/statuses", response_model=list[RideStatusOut])
def my_statuses(
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    statuses = (
        db.query(RideStatus)
        .filter(RideStatus.user_id == user.id)
        .order_by(RideStatus.created_at.desc())
        .all()
    )
    return [_out(s, user.id, db) for s in statuses]
