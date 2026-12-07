# CO-Ride backend — FastAPI + MySQL (+ FCM for push only)

No Firebase backend: no Firestore, no Firebase Auth, no Firebase Storage.
Firebase is used for exactly one thing — sending push notifications via
Firebase Cloud Messaging (FCM). Everything else is FastAPI + MySQL.

## Quick start

```sh
cd backend
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env        # edit DATABASE_URL + SECRET_KEY
.venv/bin/uvicorn app.main:app --reload
```

Docs (OpenAPI): http://localhost:8000/docs

## MySQL setup

```sql
CREATE DATABASE co_ride CHARACTER SET utf8mb4;
CREATE USER 'co_ride'@'localhost' IDENTIFIED BY 'change-me';
GRANT ALL PRIVILEGES ON co_ride.* TO 'co_ride'@'localhost';
```

Then set `DATABASE_URL=mysql+pymysql://co_ride:change-me@localhost:3306/co_ride`
in `.env`. Tables are created on startup (dev convenience); for production
use Alembic migrations against the models in `app/models.py`.

Seed demo data (Pakistani intercity statuses):

```sh
.venv/bin/python -m app.seed
```

## Auth (no passwords)

Phone OTP, custom flow:

1. `POST /auth/request-otp` `{"phone": "0301-2345678"}` — sends an SMS
   (pluggable provider in `app/sms.py`; `log` provider prints in dev).
   OTP is stored as a SHA-256 hash, expires in 5 minutes, max 5 attempts,
   resend cooldown 60 s. The plain code is never stored or logged.
2. `POST /auth/verify-otp` `{"phone": "...", "code": "123456"}` — returns
   a short-lived JWT access token (30 min) + a refresh token (7 days).
3. `POST /auth/refresh` renews the access token.

Dev mode (`DEV_MODE=true` in `.env`): `/auth/request-otp` returns the OTP
in the response (`dev_otp`) so you can test without SMS. **Never enable
in production.** The Flutter app stores tokens in `flutter_secure_storage`
only, never in SharedPreferences.

## API (all under http://localhost:8000)

| Method | Path | Notes |
|---|---|---|
| POST | /auth/request-otp | rate-limited, 60 s resend cooldown |
| POST | /auth/verify-otp | returns JWT + user |
| POST | /auth/refresh | renew access token |
| GET | /auth/me | current user |
| PATCH | /auth/me/profile | update name/photo/city/bio |
| POST | /auth/me/complete-profile | same, but 400 while incomplete |
| GET | /feed | filters: destination, origin, date_from, date_to, package_ok_only |
| POST | /statuses | profile-complete required; 3/day limit |
| GET | /statuses/{id} | |
| PATCH | /statuses/{id} | poster only, while live |
| DELETE | /statuses/{id} | cancel (poster only) |
| GET | /me/statuses | my posted statuses |
| POST | /statuses/{id}/requests | profile-complete required; 5/hour limit |
| GET | /requests/incoming | requests on my statuses |
| GET | /requests/sent | my sent requests |
| GET | /requests/{id} | poster + requester only |
| POST | /requests/{id}/accept | poster only; creates the chat |
| POST | /requests/{id}/decline | poster only |
| GET | /chats | my chats |
| GET | /chats/{id}/messages | 2 participants only |
| POST | /chats/{id}/messages | 2 participants only |
| POST | /reviews | one per ride per reviewer |
| GET | /users/{id}/reviews | |
| POST | /reports | optional block in the same call |
| POST | /blocks | |
| DELETE | /blocks/{id} | |
| GET | /me/blocked | |
| POST | /devices/register-token | FCM token (push only) |
| POST | /jobs/expire-statuses | expiry job (cron every 15 min) |
| GET | /health | |

## Server-side enforcement (never trust the client)

- Profile gate: `POST /statuses` and `POST /statuses/{id}/requests` return
  403 while the profile is incomplete (name + photo + phone-verified).
- A request is readable only by its poster and its requester.
- A chat is readable/writable only by its two participants, and only
  exists after a request was accepted (created server-side).
- Phone numbers are masked (`03xx-xxxx123`) in API responses unless the
  viewer is the owner or an accepted companion. Exact pickup points are
  never stored on a status — they are agreed in chat after acceptance.
- Blocked users are filtered server-side from the feed and from reads.
- Rate limits: 3 statuses/day, 5 requests/hour, OTP resend 60 s.
- Input validation: PK phone format, future departure (≤ 30 days),
  companion limit 1–6, message/note length caps, package weight 0.1–30 kg.
- Package requests require the poster's `acceptsPackage` and a contents
  declaration (no cash, no valuables, no illegal/prohibited items).
- Statuses auto-expire after departure (lazy on feed read + the
  `/jobs/expire-statuses` endpoint for a cron).

## Push notifications (FCM only)

1. Create a Firebase project (for FCM only), add an Android app, download
   the service-account JSON.
2. Set `FIREBASE_SERVICE_ACCOUNT_PATH=/path/to/service-account.json` in
   `.env`. **Never commit the JSON file.**
3. The app registers its FCM token via `POST /devices/register-token`.
4. The server sends FCM on: new request (to poster), accept/decline (to
   requester), new chat message (to the other participant).
5. Without the service-account path, push is a logged no-op and the API
   works normally.

## Tests (SQLite in-memory — no MySQL needed)

```sh
.venv/bin/python -m pytest tests/ -q
```

Covers: profile-gate rejection (post + request), OTP verify + JWT,
accept flow + chat creation + chat gating, package request rules,
blocked-user filtering, rate limits.

## Migrations

Dev startup creates tables automatically (`Base.metadata.create_all`).
For production, generate Alembic migrations from `app/models.py`:

```sh
.venv/bin/pip install alembic
.venv/bin/alembic init alembic   # then point env.py at app.database
```
