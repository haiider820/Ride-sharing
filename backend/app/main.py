"""CO-Ride API — FastAPI + MySQL (+ FCM for push only).

Run: uvicorn app.main:app --reload
Docs: http://localhost:8000/docs
"""
import os

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .database import Base, engine
from .routers import auth, chats, misc, requests, statuses

app = FastAPI(
    title="CO-Ride API",
    description=(
        "Carpool status app backend: FastAPI + MySQL. "
        "Push notifications via Firebase Cloud Messaging only — "
        "no other Firebase service is used."
    ),
    version="1.0.0",
)

origins = [
    o.strip()
    for o in os.environ.get("CORS_ORIGINS", "").split(",")
    if o.strip()
]
if origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=origins,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

app.include_router(auth.router)
app.include_router(statuses.router)
app.include_router(requests.router)
app.include_router(chats.router)
app.include_router(misc.router)


@app.on_event("startup")
def create_tables():
    # Dev convenience: create tables if they do not exist.
    # Production: use Alembic migrations (see README.md).
    Base.metadata.create_all(bind=engine)


@app.get("/health")
def health():
    return {"status": "ok", "service": "co-ride-api"}
