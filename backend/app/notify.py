"""Push notifications — Firebase Cloud Messaging ONLY.

firebase-admin is used for one thing: sending FCM messages. No other
Firebase service (Auth, Firestore, Storage) is used anywhere in this
backend. If FIREBASE_SERVICE_ACCOUNT_PATH is unset, push is disabled and
every send is a logged no-op — the API works fine without it.
"""
import logging
import os

logger = logging.getLogger("co_ride.fcm")

_app = None


def _get_app():
    global _app
    if _app is not None:
        return _app
    path = os.environ.get("FIREBASE_SERVICE_ACCOUNT_PATH", "")
    if not path:
        return None
    try:
        import firebase_admin
        from firebase_admin import credentials

        _app = firebase_admin.initialize_app(credentials.Certificate(path))
        return _app
    except Exception as exc:  # misconfigured key: log, don't crash the API
        logger.warning("FCM disabled (service account error): %s", exc)
        return None


def send_push(user_id: str, title: str, body: str, tokens: list[str]) -> None:
    if not tokens:
        return
    app = _get_app()
    if app is None:
        logger.info("FCM not configured; push to %s skipped: %s", user_id, title)
        return
    try:
        from firebase_admin import messaging

        message = messaging.MulticastMessage(
            notification=messaging.Notification(title=title, body=body),
            tokens=tokens,
        )
        response = messaging.send_each_for_multicast(message, app=app)
        logger.info(
            "FCM to %s: %s sent, %s failed",
            user_id,
            response.success_count,
            response.failure_count,
        )
    except Exception as exc:
        logger.warning("FCM send failed: %s", exc)
