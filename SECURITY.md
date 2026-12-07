# CO-Ride — Security

High security is a first-class requirement for this app: people trust
strangers with real travel plans. This document states the threat model,
what is enforced where, and what still needs server-side setup before
production.

**Backend: FastAPI + MySQL. Firebase is used ONLY for push notifications
(FCM) via `firebase-admin` — no Firestore, no Firebase Auth, no Firebase
Storage anywhere in CO-Ride.**

## Threat model

| Threat | Defence |
|---|---|
| Fake accounts posting/requesting | Phone OTP mandatory before any post or request; profile (name + photo + verified phone) required on top |
| Stalking via exact addresses | Feed shows general area/landmark only; coarse geo (~1 km); exact pickup only in chat after acceptance |
| Phone-number harvesting | Numbers masked (`03xx-xxxx123`) everywhere except an accepted chat |
| Spam / mass posting | Client rate limits (3 statuses/day, 5 requests/hour, OTP resend 60 s) + server-side limits in FastAPI |
| Impersonation / fake ratings | Ratings only move through real reviews, one per ride per reviewer, only for matched rides |
| Harassment / no-show / unsafe behaviour | Report categories + block (blocked users can never see or request your statuses) |
| XSS / injection in notes & chat | All free text is sanitised (tags stripped, control chars removed, length-capped) and rendered as plain text only |
| Stolen session | JWT access (30 min) + refresh (7 days) in flutter_secure_storage only, wiped on logout; never in SharedPreferences or logs |
| Secrets in the repo | No API keys, passwords or service-account JSON committed (.env.example only; see below) |

## What is enforced where

### Client (this repo — verified by tests)

- `lib/core/validation.dart` — PK phone format, future departure (≤ 30 days),
  companion limit 1–6, place names (letters only), message/note length caps,
  OTP 6 digits, package description + weight (0.1–30 kg).
- `lib/core/security.dart` — phone masking, OTP resend cooldown (60 s),
  `RateLimiter` (3 statuses/day, 5 requests/hour), coarse geo rounding.
- `lib/data/repositories.dart` (`DemoRideRepository`) — profile gating
  (incomplete profile cannot post or request), blocked-user filtering in the
  feed, accept only while spots remain and the status is live, chat threads
  only for accepted requests, one review per ride per reviewer, package
  requests only on statuses where `acceptsPackage` is true.
- `lib/data/api_client.dart` / `lib/data/api_repository.dart` — the real
  path to the FastAPI server; JWT in the Authorization header, one 401
  refresh retry, 403 profile-gate and 429 rate-limit errors surfaced to
  the UI instead of silent failures.
- `lib/data/session_store.dart` — session in flutter_secure_storage only,
  expiry-checked, cleared on logout.

### Server (FastAPI — enforced in code, tested in backend/tests/test_api.py)

- `app/deps.py` — `require_profile_complete` rejects POST /statuses and
  POST /statuses/{id}/requests with 403 when the profile is incomplete;
  `is_accepted_companion` gates chat access; phone masking in `user_out`
  (full phone only to the accepted pair); blocked users filtered out of
  the feed server-side.
- `app/routers/*` — OTP hashed in the DB (never plain), 5-minute expiry,
  max 5 attempts, 60 s resend cooldown; rate limits (3 statuses/day,
  5 requests/hour); input validation on every endpoint (PK phone, future
  departure, companion limit 1–6, message caps, package declaration for
  package requests); request readable only by poster + requester; chat
  readable only by its 2 participants after acceptance; reviews one per
  ride per reviewer, only for matched rides; report writable by the
  reporter only; status auto-expiry via `POST /jobs/expire-statuses`
  (cron on the server).
- Client limits alone are never the whole defence.

## Profile gating

Flow: OTP login → profile setup (name, photo, phone verified) →
features unlock. The feed is readable before that as a read-only preview
(demo/seeded statuses), but Post Status and Request to Join are locked in
the UI (tap → redirect to the "Complete your profile" screen) AND
rejected by the repository and by the FastAPI server (403). Completing the
profile unlocks both immediately, no restart.

## Package rules

A status can also carry a package (`RideStatus.acceptsPackage` + a short
package-terms note). Requests are `companion` or `package`
(`RideRequest.requestType`). Packages follow the same request → accept →
chat flow, with these rules:

1. **Contents must be declared.** The sender confirms the parcel holds no
   cash, no valuables and no illegal/prohibited items (checkbox on the
   request form; the server requires the declaration for package
   requests). A false declaration is a reportable offence and the
   account can be blocked.
2. **Size and weight limits.** S ≤ 5 kg, M ≤ 15 kg, L ≤ 30 kg; nothing over
   30 kg — it has to fit in a car boot. The poster sees size + weight
   before accepting.
3. **Fragile handling.** A fragile flag is shown to the carrier before
   acceptance and in the chat; the carrier may decline fragile items.
4. **Same privacy rule as people.** The package's exact pickup/drop
   addresses are exchanged in chat only after acceptance. The status and
   the feed show the general area/landmark only.
5. **No payment in the app (MVP).** Any cost split for a parcel is agreed
   in chat, exactly like a passenger fare split. No cash is carried for
   the parcel itself — see rule 1.
6. **Liability.** CO-Ride is a matching app, not a courier. The carrier
   accepts a parcel at their own discretion; the sender is responsible
   for packing it so it survives a car boot.

## Privacy by design

- No exact home address is ever required. Origin/destination default to a
  general area or landmark.
- Origin/destination geo is coarse only (rounded to ~1 km) in list queries.
- Phone numbers are masked until a request is accepted; the full number is
  visible only inside the accepted chat.
- Share-trip-with-trusted-contact shares destination + time + poster name
  only — no live location, no tracking without consent.
- Gender preference is an optional, user-controlled filter.

## Secrets

- No API keys, passwords, Firebase service-account JSON or keystores are
  committed.
- `.env.example` documents the only variables; real values live in `.env`
  (gitignored) — on the server only. The Flutter app has no secrets at all.
- The FCM service-account JSON is referenced by path in `backend/.env`
  (`FIREBASE_SERVICE_ACCOUNT_PATH`) and must live on the server only.
- Never paste a secret into chat, logs or tests.

## What still needs doing before production

1. Provision the MySQL server and set `DATABASE_URL` + a strong
   `SECRET_KEY` in `backend/.env`.
2. Wire a real SMS provider for OTP (`SMS_PROVIDER` in `backend/.env`;
   dev mode prints a fixed code to the server log — never enable it in
   production).
3. Create the Firebase project for FCM only, add the service-account
   JSON to the server (never to the repo), and set
   `FIREBASE_SERVICE_ACCOUNT_PATH`.
4. Schedule `POST /jobs/expire-statuses` on a cron (e.g. every 5 minutes)
   and run the backend behind HTTPS.
5. Rotate any key that was ever pasted in chat or committed by mistake.
