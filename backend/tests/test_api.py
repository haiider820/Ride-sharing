"""Backend smoke tests — FastAPI TestClient + SQLite in-memory.

No MySQL needed. MySQL stays the real target; SQLite only proves the
routes and the server-side rules behave.
"""
import os

os.environ["DATABASE_URL"] = "sqlite://"
os.environ["SECRET_KEY"] = "test-secret"
os.environ["DEV_MODE"] = "true"
os.environ["DEV_OTP"] = "123456"

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import models
from app.database import Base, get_db
from app.main import app

engine = create_engine(
    "sqlite://",
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSession = sessionmaker(bind=engine)
Base.metadata.create_all(bind=engine)


def _override_db():
    db = TestingSession()
    try:
        yield db
    finally:
        db.close()


app.dependency_overrides[get_db] = _override_db
client = TestClient(app)

from datetime import datetime as _dt, timedelta as _td


def _future_iso() -> str:
    return (_dt.utcnow() + _td(days=2)).replace(microsecond=0).isoformat()


FUTURE = _future_iso()


def _otp_headers(phone: str) -> dict[str, str]:
    r = client.post("/auth/request-otp", json={"phone": phone})
    assert r.status_code == 200, r.text
    code = r.json()["dev_otp"]
    r = client.post("/auth/verify-otp", json={"phone": phone, "code": code})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def _complete_profile(headers: dict[str, str]) -> None:
    r = client.patch(
        "/auth/me/profile",
        json={
            "name": "Test User",
            "photo_url": "https://example.com/photo.jpg",
            "city": "Lahore",
        },
        headers=headers,
    )
    assert r.status_code == 200, r.text
    assert r.json()["is_profile_complete"] is True


def _post_status(headers: dict[str, str], **overrides) -> dict:
    payload = {
        "origin_text": "DHA Lahore",
        "destination_text": "Rawalpindi",
        "departure_time": FUTURE,
        "companion_limit": 2,
    }
    payload.update(overrides)
    r = client.post("/statuses", json=payload, headers=headers)
    assert r.status_code == 201, r.text
    return r.json()


def test_otp_and_jwt_flow():
    headers = _otp_headers("03010000001")
    r = client.get("/auth/me", headers=headers)
    assert r.status_code == 200
    assert r.json()["is_phone_verified"] is True
    assert r.json()["is_profile_complete"] is False  # no name/photo yet


def test_profile_gate_rejects_post_and_request():
    poster = _otp_headers("03010000002")
    # Incomplete profile: post is rejected server-side (403).
    r = client.post(
        "/statuses",
        json={
            "origin_text": "DHA Lahore",
            "destination_text": "Rawalpindi",
            "departure_time": FUTURE,
        },
        headers=poster,
    )
    assert r.status_code == 403, r.text
    # Complete the profile, then posting works.
    _complete_profile(poster)
    status = _post_status(poster)
    # A second, incomplete user cannot request.
    requester = _otp_headers("03010000003")
    r = client.post(
        f"/statuses/{status['id']}/requests",
        json={"message": "Hi"},
        headers=requester,
    )
    assert r.status_code == 403, r.text
    _complete_profile(requester)
    r = client.post(
        f"/statuses/{status['id']}/requests",
        json={"message": "Hi"},
        headers=requester,
    )
    assert r.status_code == 201, r.text


def test_accept_flow_creates_chat_and_gates_it():
    poster = _otp_headers("03010000004")
    _complete_profile(poster)
    status = _post_status(poster)
    rider = _otp_headers("03010000005")
    _complete_profile(rider)
    stranger = _otp_headers("03010000006")
    _complete_profile(stranger)

    r = client.post(
        f"/statuses/{status['id']}/requests",
        json={"message": "Can I join?"},
        headers=rider,
    )
    req_id = r.json()["id"]
    # The stranger cannot read the request (poster + requester only).
    r = client.get(f"/requests/{req_id}", headers=stranger)
    assert r.status_code == 403
    # Accept -> chat exists for the two parties only.
    r = client.post(f"/requests/{req_id}/accept", headers=poster)
    assert r.status_code == 200
    assert r.json()["status"] == "accepted"
    r = client.get("/chats", headers=rider)
    assert r.status_code == 200
    assert len(r.json()) == 1
    chat_id = r.json()[0]["id"]
    r = client.get(f"/chats/{chat_id}/messages", headers=stranger)
    assert r.status_code == 404
    r = client.post(
        f"/chats/{chat_id}/messages",
        json={"text": "Where is the pickup?"},
        headers=rider,
    )
    assert r.status_code == 201
    r = client.get(f"/chats/{chat_id}/messages", headers=poster)
    assert len(r.json()) == 1
    assert r.json()[0]["text"] == "Where is the pickup?"


def test_package_request_rules():
    poster = _otp_headers("03010000007")
    _complete_profile(poster)
    status = _post_status(poster)  # accepts_package=False
    sender = _otp_headers("03010000008")
    _complete_profile(sender)
    # Package request refused: poster does not carry packages.
    r = client.post(
        f"/statuses/{status['id']}/requests",
        json={
            "request_type": "package",
            "package_description": "Books",
            "package_size": "m",
            "package_weight": 8,
            "contents_declared": True,
        },
        headers=sender,
    )
    assert r.status_code == 400, r.text
    # Poster who accepts packages, but no contents declaration.
    status2 = _post_status(poster, accepts_package=True)
    r = client.post(
        f"/statuses/{status2['id']}/requests",
        json={
            "request_type": "package",
            "package_description": "Books",
            "package_size": "m",
            "package_weight": 8,
            "contents_declared": False,
        },
        headers=sender,
    )
    assert r.status_code == 400, r.text
    # Declared + within limits: accepted.
    r = client.post(
        f"/statuses/{status2['id']}/requests",
        json={
            "request_type": "package",
            "package_description": "Books",
            "package_size": "m",
            "package_weight": 8,
            "contents_declared": True,
            "dropoff_contact": "Hina, 03005551234",
        },
        headers=sender,
    )
    assert r.status_code == 201, r.text
    assert r.json()["request_type"] == "package"


def test_blocked_user_filtered_from_feed():
    a = _otp_headers("03010000009")
    _complete_profile(a)
    b = _otp_headers("03010000010")
    _complete_profile(b)
    _post_status(b)
    r = client.get("/feed", headers=a)
    assert len(r.json()) >= 1
    blocked_id = r.json()[0]["user_id"]
    r = client.post("/blocks", json={"blocked_id": blocked_id}, headers=a)
    assert r.status_code == 201
    r = client.get("/feed", headers=a)
    assert all(s["user_id"] != blocked_id for s in r.json())


def test_rate_limit_statuses_per_day():
    user = _otp_headers("03010000011")
    _complete_profile(user)
    for _ in range(3):
        _post_status(user)
    r = client.post(
        "/statuses",
        json={
            "origin_text": "DHA Lahore",
            "destination_text": "Rawalpindi",
            "departure_time": FUTURE,
        },
        headers=user,
    )
    assert r.status_code == 429


def test_feed_masks_phone_until_accepted():
    poster = _otp_headers("03010000012")
    _complete_profile(poster)
    status = _post_status(poster)
    rider = _otp_headers("03010000013")
    _complete_profile(rider)
    r = client.get("/feed", headers=rider)
    poster_in_feed = [s for s in r.json() if s["id"] == status["id"]][0]
    assert poster_in_feed["poster"]["phone"].startswith("03xx-")
    # After acceptance, the rider sees the full number.
    r = client.post(
        f"/statuses/{status['id']}/requests", json={}, headers=rider
    )
    req_id = r.json()["id"]
    client.post(f"/requests/{req_id}/accept", headers=poster)
    r = client.get(f"/users/{poster_in_feed['poster']['id']}", headers=rider)
    assert r.json()["phone"] == "03010000012"
