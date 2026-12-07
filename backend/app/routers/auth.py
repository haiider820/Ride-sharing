"""Auth: custom phone-OTP flow + JWT. No passwords, no Firebase Auth.

Flow: POST /auth/request-otp -> (SMS) -> POST /auth/verify-otp ->
access + refresh JWT. The refresh token is stored hashed in the DB.
"""
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import get_current_user, user_out
from ..models import OtpCode, RefreshToken, User
from ..schemas import (
    ProfilePatchIn,
    RefreshIn,
    RequestOtpIn,
    RequestOtpOut,
    TokenOut,
    UserOut,
    VerifyOtpIn,
)
from ..security import (
    DEV_MODE,
    OTP_MAX_ATTEMPTS,
    OTP_RESEND_SECONDS,
    OTP_TTL_MINUTES,
    create_access_token,
    create_refresh_token,
    decode_token,
    hash_value,
    new_otp,
)
from ..sms import send_otp_sms

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/request-otp", response_model=RequestOtpOut)
def request_otp(payload: RequestOtpIn, db: Session = Depends(get_db)):
    phone = payload.phone
    last = (
        db.query(OtpCode)
        .filter(OtpCode.phone == phone)
        .order_by(OtpCode.created_at.desc())
        .first()
    )
    if last is not None:
        elapsed = (datetime.utcnow() - last.created_at).total_seconds()
        if elapsed < OTP_RESEND_SECONDS:
            raise HTTPException(
                status_code=429,
                detail=f"Wait {int(OTP_RESEND_SECONDS - elapsed)}s before requesting another code.",
            )
    code = new_otp()
    otp = OtpCode(
        phone=phone,
        code_hash=hash_value(code),
        expires_at=datetime.utcnow() + timedelta(minutes=OTP_TTL_MINUTES),
    )
    db.add(otp)
    db.commit()
    send_otp_sms(phone, code)
    # Dev mode only: the code comes back in the response for local testing.
    return RequestOtpOut(
        message="Code sent.",
        dev_otp=code if DEV_MODE else None,
    )


@router.post("/verify-otp", response_model=TokenOut)
def verify_otp(payload: VerifyOtpIn, db: Session = Depends(get_db)):
    otp = (
        db.query(OtpCode)
        .filter(
            OtpCode.phone == payload.phone,
            OtpCode.used.is_(False),
        )
        .order_by(OtpCode.created_at.desc())
        .first()
    )
    if otp is None:
        raise HTTPException(status_code=400, detail="No code was requested for this number.")
    if otp.expires_at < datetime.utcnow():
        raise HTTPException(status_code=400, detail="Code has expired.")
    if otp.attempts >= OTP_MAX_ATTEMPTS:
        raise HTTPException(status_code=429, detail="Too many attempts. Request a new code.")
    if hash_value(payload.code) != otp.code_hash:
        otp.attempts += 1
        db.commit()
        raise HTTPException(status_code=400, detail="Wrong code.")
    otp.used = True
    user = db.query(User).filter(User.phone == payload.phone).first()
    if user is None:
        user = User(phone=payload.phone, is_phone_verified=True)
        db.add(user)
    else:
        user.is_phone_verified = True
    db.commit()
    db.refresh(user)
    access = create_access_token(user.id)
    refresh = create_refresh_token(user.id)
    db.add(
        RefreshToken(
            user_id=user.id,
            token_hash=hash_value(refresh),
            expires_at=datetime.utcnow() + timedelta(days=7),
        )
    )
    db.commit()
    return TokenOut(
        access_token=access,
        refresh_token=refresh,
        user=user_out(user, user.id, db),
    )


@router.post("/refresh", response_model=TokenOut)
def refresh(payload: RefreshIn, db: Session = Depends(get_db)):
    user_id = decode_token(payload.refresh_token, expected_type="refresh")
    if user_id is None:
        raise HTTPException(status_code=401, detail="Invalid refresh token.")
    stored = (
        db.query(RefreshToken)
        .filter(
            RefreshToken.user_id == user_id,
            RefreshToken.token_hash == hash_value(payload.refresh_token),
            RefreshToken.expires_at > datetime.utcnow(),
        )
        .first()
    )
    if stored is None:
        raise HTTPException(status_code=401, detail="Refresh token not recognised.")
    user = db.query(User).get(user_id)
    if user is None:
        raise HTTPException(status_code=401, detail="User not found.")
    access = create_access_token(user.id)
    return TokenOut(
        access_token=access,
        refresh_token=payload.refresh_token,
        user=user_out(user, user.id, db),
    )


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return user_out(user, user.id, db)


@router.patch("/me/profile", response_model=UserOut)
def update_profile(
    payload: ProfilePatchIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if payload.name is not None:
        user.name = payload.name
    if payload.photo_url is not None:
        user.photo_url = payload.photo_url
    if payload.city is not None:
        user.city = payload.city
    if payload.bio is not None:
        user.bio = payload.bio
    if payload.gender_preference is not None:
        user.gender_preference = payload.gender_preference
    user.is_profile_complete = user.profile_complete
    db.commit()
    db.refresh(user)
    return user_out(user, user.id, db)


@router.post("/me/complete-profile", response_model=UserOut)
def complete_profile(
    payload: ProfilePatchIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Same as PATCH /me/profile, but refuses to succeed while the
    profile is still incomplete — the client can tell the user exactly
    what is missing."""
    updated = update_profile(payload, user, db)
    if not updated.is_profile_complete:
        raise HTTPException(
            status_code=400,
            detail="Profile is still incomplete: name, photo and phone verification are required.",
        )
    return updated
