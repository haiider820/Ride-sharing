"""Pydantic schemas — request/response shapes for the REST API.
Validation here is server-side: the client is never trusted."""
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, field_validator

from .security import normalise_pk_phone, valid_place_name

GenderPreference = Literal["any", "womenOnly", "menOnly"]
PostType = Literal["rideShare"]
RequestType = Literal["companion", "package"]
PackageSize = Literal["s", "m", "l"]
ReportReason = Literal[
    "harassment", "noShow", "unsafeBehaviour", "spam", "fakeProfile", "other"
]


class RequestOtpIn(BaseModel):
    phone: str

    @field_validator("phone")
    @classmethod
    def _phone(cls, v: str) -> str:
        normalised = normalise_pk_phone(v)
        if normalised is None:
            raise ValueError("Enter a valid Pakistani mobile number.")
        return normalised


class RequestOtpOut(BaseModel):
    message: str
    dev_otp: str | None = None  # dev mode only, never in production


class VerifyOtpIn(BaseModel):
    phone: str
    code: str

    @field_validator("phone")
    @classmethod
    def _phone(cls, v: str) -> str:
        normalised = normalise_pk_phone(v)
        if normalised is None:
            raise ValueError("Enter a valid Pakistani mobile number.")
        return normalised

    @field_validator("code")
    @classmethod
    def _code(cls, v: str) -> str:
        if not (len(v.strip()) == 6 and v.strip().isdigit()):
            raise ValueError("Enter the 6-digit code.")
        return v.strip()


class TokenOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user: "UserOut"


class RefreshIn(BaseModel):
    refresh_token: str


class UserOut(BaseModel):
    id: str
    name: str
    photo_url: str | None
    phone: str  # masked unless the viewer is the owner / accepted companion
    city: str | None
    bio: str | None
    is_verified: bool
    is_phone_verified: bool
    is_profile_complete: bool
    rating: float
    rating_count: int
    trip_count: int
    created_at: datetime


class ProfilePatchIn(BaseModel):
    name: str | None = None
    photo_url: str | None = None
    city: str | None = None
    bio: str | None = None
    gender_preference: GenderPreference | None = None

    @field_validator("name")
    @classmethod
    def _name(cls, v: str | None) -> str | None:
        if v is None:
            return None
        v = v.strip()
        if not (2 <= len(v) <= 50) or not valid_place_name(v):
            raise ValueError("Name can only contain letters, spaces and hyphens.")
        return v

    @field_validator("city")
    @classmethod
    def _city(cls, v: str | None) -> str | None:
        if v is None or v.strip() == "":
            return None
        if not valid_place_name(v):
            raise ValueError("City can only contain letters, spaces and hyphens.")
        return v.strip()


class RideStatusIn(BaseModel):
    origin_text: str
    destination_text: str
    departure_time: datetime
    notes: str = ""
    companion_limit: int = 1
    gender_preference: GenderPreference = "any"
    has_vehicle: bool = False
    vehicle_details: str | None = None
    fare_split: bool = False
    accepts_package: bool = False
    package_terms: str = ""
    tags: list[str] = []

    @field_validator("origin_text", "destination_text")
    @classmethod
    def _place(cls, v: str) -> str:
        if not valid_place_name(v):
            raise ValueError("Place names can only contain letters, spaces and hyphens.")
        return v.strip()

    @field_validator("departure_time")
    @classmethod
    def _future(cls, v: datetime) -> datetime:
        now = datetime.utcnow()
        if v <= now:
            raise ValueError("Departure must be in the future.")
        if (v - now).days > 30:
            raise ValueError("Departure must be within 30 days.")
        return v

    @field_validator("companion_limit")
    @classmethod
    def _limit(cls, v: int) -> int:
        if not 1 <= v <= 6:
            raise ValueError("Companion limit must be 1–6.")
        return v

    @field_validator("notes", "package_terms")
    @classmethod
    def _caps(cls, v: str) -> str:
        if len(v) > 300:
            raise ValueError("Text must be 300 characters or fewer.")
        return v


class RideStatusOut(BaseModel):
    id: str
    user_id: str
    origin_text: str
    destination_text: str
    departure_time: datetime
    notes: str
    companion_limit: int
    companions_accepted: int
    spots_left: int
    gender_preference: str
    has_vehicle: bool
    vehicle_details: str | None
    fare_split: bool
    accepts_package: bool
    package_terms: str
    post_type: str
    tags: list[str]
    status: str
    created_at: datetime
    poster: UserOut | None = None


class RideRequestIn(BaseModel):
    message: str = ""
    request_type: RequestType = "companion"
    package_description: str | None = None
    package_size: PackageSize | None = None
    package_weight: float | None = None
    dropoff_contact: str | None = None
    contents_declared: bool = False

    @field_validator("message")
    @classmethod
    def _msg(cls, v: str) -> str:
        if len(v) > 200:
            raise ValueError("Message must be 200 characters or fewer.")
        return v


class RideRequestOut(BaseModel):
    id: str
    ride_status_id: str
    requester_id: str
    request_type: str
    message: str
    package_description: str | None
    package_size: str | None
    package_weight: float | None
    dropoff_contact: str | None
    status: str
    created_at: datetime
    requester: UserOut | None = None
    ride_status: RideStatusOut | None = None


class ChatMessageIn(BaseModel):
    text: str

    @field_validator("text")
    @classmethod
    def _text(cls, v: str) -> str:
        v = v.strip()
        if not v:
            raise ValueError("Message is empty.")
        if len(v) > 1000:
            raise ValueError("Message must be 1000 characters or fewer.")
        return v


class ChatMessageOut(BaseModel):
    id: str
    chat_id: str
    sender_id: str
    text: str
    created_at: datetime


class ChatOut(BaseModel):
    id: str
    ride_status_id: str
    participant_ids: list[str]
    last_message: ChatMessageOut | None = None


class ReviewIn(BaseModel):
    ride_status_id: str
    to_user_id: str
    rating: int
    comment: str = ""

    @field_validator("rating")
    @classmethod
    def _rating(cls, v: int) -> int:
        if not 1 <= v <= 5:
            raise ValueError("Rating must be 1–5.")
        return v


class ReviewOut(BaseModel):
    id: str
    ride_status_id: str
    from_user_id: str
    to_user_id: str
    rating: int
    comment: str
    created_at: datetime


class ReportIn(BaseModel):
    reported_user_id: str
    ride_status_id: str | None = None
    reason: ReportReason
    details: str = ""
    block: bool = False


class BlockIn(BaseModel):
    blocked_id: str


class DeviceTokenIn(BaseModel):
    token: str
    platform: str = "android"
