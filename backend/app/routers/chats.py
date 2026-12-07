"""Chats: readable only by the two participants, and only after a
request was accepted (chats are created server-side on acceptance)."""
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import get_current_user
from ..models import Chat, ChatMessage, DeviceToken, User
from ..notify import send_push
from ..schemas import ChatMessageIn, ChatMessageOut, ChatOut
from ..security import sanitise_free_text

router = APIRouter(tags=["chats"])


def _chat_or_404(chat_id: str, user: User, db: Session) -> Chat:
    chat = db.query(Chat).get(chat_id)
    if chat is None or user.id not in chat.participants():
        raise HTTPException(status_code=404, detail="Chat not found.")
    return chat


def _out(chat: Chat, db: Session) -> ChatOut:
    last = (
        db.query(ChatMessage)
        .filter(ChatMessage.chat_id == chat.id)
        .order_by(ChatMessage.created_at.desc())
        .first()
    )
    return ChatOut(
        id=chat.id,
        ride_status_id=chat.ride_status_id,
        participant_ids=chat.participants(),
        last_message=ChatMessageOut(
            id=last.id,
            chat_id=last.chat_id,
            sender_id=last.sender_id,
            text=last.text,
            created_at=last.created_at,
        )
        if last
        else None,
    )


@router.get("/chats", response_model=list[ChatOut])
def my_chats(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    chats = (
        db.query(Chat)
        .filter((Chat.participant_a == user.id) | (Chat.participant_b == user.id))
        .order_by(Chat.created_at.desc())
        .all()
    )
    return [_out(c, db) for c in chats]


@router.get("/chats/{chat_id}", response_model=ChatOut)
def get_chat(
    chat_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return _out(_chat_or_404(chat_id, user, db), db)


@router.get("/chats/{chat_id}/messages", response_model=list[ChatMessageOut])
def get_messages(
    chat_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    chat = _chat_or_404(chat_id, user, db)
    messages = (
        db.query(ChatMessage)
        .filter(ChatMessage.chat_id == chat.id)
        .order_by(ChatMessage.created_at)
        .all()
    )
    return [
        ChatMessageOut(
            id=m.id,
            chat_id=m.chat_id,
            sender_id=m.sender_id,
            text=m.text,
            created_at=m.created_at,
        )
        for m in messages
    ]


@router.post("/chats/{chat_id}/messages", response_model=ChatMessageOut, status_code=201)
def send_message(
    chat_id: str,
    payload: ChatMessageIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    chat = _chat_or_404(chat_id, user, db)
    message = ChatMessage(
        chat_id=chat.id,
        sender_id=user.id,
        text=sanitise_free_text(payload.text, 1000),
    )
    db.add(message)
    db.commit()
    db.refresh(message)
    other_id = chat.participant_b if chat.participant_a == user.id else chat.participant_a
    tokens = [t.token for t in db.query(DeviceToken).filter(DeviceToken.user_id == other_id)]
    send_push(other_id, "New message", f"{user.name}: {message.text[:80]}", tokens)
    return ChatMessageOut(
        id=message.id,
        chat_id=message.chat_id,
        sender_id=message.sender_id,
        text=message.text,
        created_at=message.created_at,
    )
