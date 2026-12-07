"""SQLAlchemy models — one table per spec entity. MySQL is the target;
SQLite is used only for tests (same models, same constraints)."""
import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .database import Base


def _id() -> str:
    return uuid.uuid4().hex


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    name: Mapped[str] = mapped_column(String(50), default="Traveller")
    photo_url: Mapped[str | None] = mapped_column(String(500), nullable=True)
    phone: Mapped[str] = mapped_column(String(20), unique=True, nullable=False)
    email: Mapped[str | None] = mapped_column(String(200), nullable=True)
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False)
    is_phone_verified: Mapped[bool] = mapped_column(Boolean, default=False)
    rating: Mapped[float] = mapped_column(Float, default=0.0)
    rating_count: Mapped[int] = mapped_column(Integer, default=0)
    trip_count: Mapped[int] = mapped_column(Integer, default=0)
    gender_preference: Mapped[str] = mapped_column(String(20), default="any")
    city: Mapped[str | None] = mapped_column(String(60), nullable=True)
    bio: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_profile_complete: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    @property
    def profile_complete(self) -> bool:
        """Profile gate — name + photo + phone-verified (city optional)."""
        return (
            bool(self.name)
            and len(self.name.strip()) >= 2
            and self.name.strip().lower() != "traveller"
            and bool(self.photo_url and self.photo_url.strip())
            and self.is_phone_verified
        )


class OtpCode(Base):
    """OTP codes: hashed, expiring, attempt-limited. Plain OTP is never stored."""
    __tablename__ = "otp_codes"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    phone: Mapped[str] = mapped_column(String(20), nullable=False, index=True)
    code_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    used: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("users.id"), nullable=False, index=True
    )
    token_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class RideStatus(Base):
    __tablename__ = "ride_statuses"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("users.id"), nullable=False, index=True
    )
    origin_text: Mapped[str] = mapped_column(String(60), nullable=False)
    origin_lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    origin_lng: Mapped[float | None] = mapped_column(Float, nullable=True)
    destination_text: Mapped[str] = mapped_column(String(60), nullable=False)
    destination_lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    destination_lng: Mapped[float | None] = mapped_column(Float, nullable=True)
    departure_time: Mapped[datetime] = mapped_column(DateTime, nullable=False, index=True)
    notes: Mapped[str] = mapped_column(Text, default="")
    companion_limit: Mapped[int] = mapped_column(Integer, default=1)
    companions_accepted: Mapped[int] = mapped_column(Integer, default=0)
    gender_preference: Mapped[str] = mapped_column(String(20), default="any")
    has_vehicle: Mapped[bool] = mapped_column(Boolean, default=False)
    vehicle_details: Mapped[str | None] = mapped_column(String(80), nullable=True)
    fare_split: Mapped[bool] = mapped_column(Boolean, default=False)
    accepts_package: Mapped[bool] = mapped_column(Boolean, default=False)
    package_terms: Mapped[str] = mapped_column(Text, default="")
    post_type: Mapped[str] = mapped_column(String(20), default="rideShare")
    tags: Mapped[str] = mapped_column(String(500), default="")  # comma-separated
    status: Mapped[str] = mapped_column(String(20), default="active", index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    poster = relationship("User", backref="statuses")

    @property
    def spots_left(self) -> int:
        return self.companion_limit - self.companions_accepted

    def effective_status(self, now: datetime | None = None) -> str:
        now = now or datetime.utcnow()
        if self.status == "active" and self.departure_time < now:
            return "expired"
        if self.status in ("active", "matched") and self.spots_left <= 0:
            return "full"
        return self.status


class RideRequest(Base):
    __tablename__ = "ride_requests"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    ride_status_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("ride_statuses.id"), nullable=False, index=True
    )
    requester_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("users.id"), nullable=False, index=True
    )
    request_type: Mapped[str] = mapped_column(String(20), default="companion")
    message: Mapped[str] = mapped_column(Text, default="")
    package_description: Mapped[str | None] = mapped_column(String(120), nullable=True)
    package_size: Mapped[str | None] = mapped_column(String(5), nullable=True)
    package_weight: Mapped[float | None] = mapped_column(Float, nullable=True)
    dropoff_contact: Mapped[str | None] = mapped_column(String(60), nullable=True)
    status: Mapped[str] = mapped_column(String(20), default="pending", index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class Chat(Base):
    """One chat per accepted request. Created server-side on acceptance —
    clients never create chats."""
    __tablename__ = "chats"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    ride_status_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("ride_statuses.id"), nullable=False, index=True
    )
    participant_a: Mapped[str] = mapped_column(String(32), nullable=False)
    participant_b: Mapped[str] = mapped_column(String(32), nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    def participants(self) -> list[str]:
        return [self.participant_a, self.participant_b]


class ChatMessage(Base):
    __tablename__ = "chat_messages"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    chat_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("chats.id"), nullable=False, index=True
    )
    sender_id: Mapped[str] = mapped_column(String(32), nullable=False)
    text: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class Review(Base):
    __tablename__ = "reviews"
    __table_args__ = (
        UniqueConstraint("ride_status_id", "from_user_id", name="uq_review_per_ride"),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    ride_status_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("ride_statuses.id"), nullable=False, index=True
    )
    from_user_id: Mapped[str] = mapped_column(String(32), nullable=False)
    to_user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("users.id"), nullable=False, index=True
    )
    rating: Mapped[int] = mapped_column(Integer, nullable=False)
    comment: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class Report(Base):
    __tablename__ = "reports"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    reporter_id: Mapped[str] = mapped_column(String(32), nullable=False, index=True)
    reported_user_id: Mapped[str] = mapped_column(String(32), nullable=False, index=True)
    ride_status_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    reason: Mapped[str] = mapped_column(String(30), nullable=False)
    details: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class Block(Base):
    __tablename__ = "blocks"
    __table_args__ = (
        UniqueConstraint("blocker_id", "blocked_id", name="uq_block_pair"),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    blocker_id: Mapped[str] = mapped_column(String(32), nullable=False, index=True)
    blocked_id: Mapped[str] = mapped_column(String(32), nullable=False, index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)


class DeviceToken(Base):
    """FCM device tokens — push notifications only."""
    __tablename__ = "device_tokens"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=_id)
    user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey("users.id"), nullable=False, index=True
    )
    token: Mapped[str] = mapped_column(String(500), unique=True, nullable=False)
    platform: Mapped[str] = mapped_column(String(20), default="android")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)
