"""Auth + validation helpers: OTP hashing, JWT, PK phone rules.

No passwords anywhere. OTPs are stored as SHA-256 hashes with a 5-minute
expiry and max 5 attempts; the plain code is never stored or logged.
"""
import hashlib
import os
import re
import secrets
from datetime import datetime, timedelta

from jose import JWTError, jwt

SECRET_KEY = os.environ.get("SECRET_KEY", "change-me-to-a-long-random-secret")
ALGORITHM = "HS256"
ACCESS_TOKEN_MINUTES = 30
REFRESH_TOKEN_DAYS = 7
OTP_TTL_MINUTES = 5
OTP_MAX_ATTEMPTS = 5
OTP_RESEND_SECONDS = 60
DEV_MODE = os.environ.get("DEV_MODE", "false").lower() == "true"
DEV_OTP = os.environ.get("DEV_OTP", "123456")


def hash_value(value: str) -> str:
    return hashlib.sha256(value.encode()).hexdigest()


def new_otp() -> str:
    """6-digit code. Dev mode returns the fixed dev code for local testing."""
    if DEV_MODE:
        return DEV_OTP
    return f"{secrets.randbelow(900000) + 100000}"


def create_access_token(user_id: str) -> str:
    now = datetime.utcnow()
    payload = {
        "sub": user_id,
        "type": "access",
        "iat": now,
        "exp": now + timedelta(minutes=ACCESS_TOKEN_MINUTES),
    }
    return jwt.encode(payload, SECRET_KEY, algorithm=ALGORITHM)


def create_refresh_token(user_id: str) -> str:
    now = datetime.utcnow()
    payload = {
        "sub": user_id,
        "type": "refresh",
        "iat": now,
        "exp": now + timedelta(days=REFRESH_TOKEN_DAYS),
    }
    return jwt.encode(payload, SECRET_KEY, algorithm=ALGORITHM)


def decode_token(token: str, expected_type: str = "access") -> str | None:
    """Returns the user id, or None for an invalid/expired/wrong-type token."""
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
    except JWTError:
        return None
    if payload.get("type") != expected_type:
        return None
    return payload.get("sub")


# --- Validation (mirrors lib/core/validation.dart) -------------------------

def normalise_pk_phone(raw: str) -> str | None:
    digits = re.sub(r"[^0-9]", "", raw or "")
    if len(digits) == 11 and digits.startswith("03"):
        return digits
    if len(digits) == 12 and digits.startswith("92"):
        local = "0" + digits[2:]
        if local.startswith("03"):
            return local
    return None


def mask_phone(phone: str) -> str:
    digits = re.sub(r"[^0-9]", "", phone or "")
    local = "0" + digits[2:] if len(digits) == 12 and digits.startswith("92") else digits
    if len(local) != 11:
        return "03xx-xxxxxxx"
    return f"03xx-xxxx{local[8:]}"


_PLACE_RE = re.compile(r"^[A-Za-zÀ-ÿ'’\- ]+$")


def valid_place_name(value: str) -> bool:
    v = (value or "").strip()
    return 2 <= len(v) <= 60 and bool(_PLACE_RE.match(v))


def sanitise_free_text(value: str, max_length: int = 300) -> str:
    out = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", "", value or "")
    out = re.sub(r"<[^>]*>", "", out).strip()
    return out[:max_length].rstrip() if len(out) > max_length else out
