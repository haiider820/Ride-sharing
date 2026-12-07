# CO-Ride — Carpool Status App

Post a trip status, find companions heading the same way, travel together.
A ride can carry a person, a package, or both.

## What it is

CO-Ride is a lightweight Flutter carpool/ride-matching app built around
status posts and departure times. Instead of browsing fixed routes, a user
posts a short status — "Going to Rawalpindi tomorrow at 3 PM" — and anyone
heading the same way can request to join. If the poster accepts, the two
chat, confirm details and travel together.

## Backend: FastAPI + MySQL (+ FCM for push only)

There is **no Firebase backend**. The backend is FastAPI (Python) +
MySQL, in `backend/`. Firebase is used ONLY for push notifications
(FCM) — `firebase-admin` sends notifications, nothing else.

```sh
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
cp .env.example .env   # set DATABASE_URL, SECRET_KEY, SMS settings
.venv/bin/python -m app.seed      # demo Pakistani intercity data
.venv/bin/uvicorn app.main:app --reload
# API docs: http://localhost:8000/docs
```

MySQL setup and the full endpoint table are in `backend/README.md`.
Tests run without a live MySQL (SQLite in-memory for tests only):

```sh
.venv/bin/python -m pytest tests/ -q
```

## Run the app (demo build — no server needed)

The app runs fully on a seeded demo backend (realistic Pakistani intercity
statuses). No server, no keys, no SMS.

```sh
cd co-ride
~/flutter_sdk_335/bin/flutter pub get
~/flutter_sdk_335/bin/flutter analyze   # must be 0 issues
~/flutter_sdk_335/bin/flutter test      # must pass
~/flutter_sdk_335/bin/flutter run
```

Demo login: any Pakistani mobile number (e.g. `0301-2345678`) — the OTP
screen accepts any 6-digit code and says so on screen. After login,
complete your profile (name + photo + verified phone) to unlock posting
and requesting; the feed is browsable before that as a read-only preview.

## Run the app against the real backend

```sh
~/flutter_sdk_335/bin/flutter run \
  --dart-define API_BASE_URL=http://localhost:8000
```

With `API_BASE_URL` set, the app uses the FastAPI client (`lib/data/api_client.dart`
+ `lib/data/api_repository.dart`) for auth, feed, posting, requests, chat,
reviews, reports and blocks. Without it, the app runs on the demo backend
(clearly labelled demo-only). The repository interface is the same either
way, so no screen changes when switching.

Auth in API mode: `/auth/request-otp` sends a real SMS code (dev mode on
the server prints a fixed code to the log — see `backend/README.md`);
`/auth/verify-otp` returns JWT access + refresh tokens, stored in
`flutter_secure_storage` only.

## Profile gating

OTP login → profile setup (name, photo, phone verified) → Post Status
and Request to Join unlock. The feed stays visible beforehand in read-only
preview mode. Tapping a locked button redirects to the "Complete your
profile" screen. Gating is enforced in the repository (demo AND the
FastAPI server rejects POST /statuses and POST /statuses/{id}/requests
with 403 when the profile is incomplete) and in the UI; completing the
profile unlocks both buttons immediately, no app restart.

## Package support

A status can also carry a package (`RideStatus.acceptsPackage` + short
package-terms note on the Post Status form). A request is either
`companion` or `package` (`RideRequest.requestType`); a package request
carries a description, approximate size/weight and a drop-off contact.
The same request → accept → chat flow applies, and the package's exact
pickup/drop is shared in chat only after acceptance. Package rules
(contents declaration, limits, liability) are in SECURITY.md.

## Project layout

```
lib/
  main.dart                 routes (Navigator 1, named routes)
  theme/co_ride_theme.dart  CO-Ride palette (slate-indigo / orange / sky)
  core/validation.dart      input validation (phone, dates, limits, packages)
  core/security.dart        phone masking, OTP cooldown, rate limits, coarse geo
  models/models.dart        User, RideStatus, RideRequest, Chat, Review, Report
  data/repositories.dart    repository interfaces + demo implementation
  data/api_client.dart      REST client (JWT, 401 refresh retry, error mapping)
  data/api_mappers.dart     JSON <-> model mappers
  data/api_repository.dart  Api*Repository implementations of the interfaces
  data/demo_seed.dart       realistic Pakistani intercity demo data
  data/session_store.dart   secure-storage session + demo OTP auth + API tokens
  providers.dart            Riverpod providers (API vs demo chosen by dart-define)
  widgets/route_line.dart   CO-Ride's living thing: animated route-line
  widgets/common.dart       StatusCard, UserAvatar, formatting
  screens/auth.dart         splash, onboarding, phone login, OTP
  screens/home.dart         home shell, feed, post status (person/package)
  screens/status.dart       status detail, my rides, requests
  screens/chat.dart         chat list, 1:1 chat (after acceptance only)
  screens/profile.dart      profile, edit/setup, rate & review, settings, report
backend/
  app/                      FastAPI app (routers, models, schemas, security)
  tests/test_api.py         TestClient smoke tests (profile gate, accept flow)
  requirements.txt          pinned deps
  .env.example              DATABASE_URL, SECRET_KEY, SMS, FCM settings
  README.md                 MySQL setup, run commands, endpoint table, FCM setup
test/                       unit + widget + API-client + backend-contract tests
SECURITY.md                 threat model, package rules, production checklist
APP_BRIEF.md                design brief (Rule 10 research, palette, screens)
```

## Design

Built from the Haider design kit (`haider-design-kit`, `haider_ui` 0.4.0):
dark theme default, Plus Jakarta Sans via `HaiderText.*`, spacing only
4/8/12/16/24/32/48, one primary (road orange `#FF8A3D`) + one accent
(sky `#7DD3FC`) on a deep slate-indigo background (`#12102B`). The living
thing is an animated route-line (CustomPainter) on splash + empty states
only — hero screens get one, work screens get none. See APP_BRIEF.md.

## PC APK build (Haider's PC only — the VM cannot build APKs)

The VM's Gradle daemon IPC is broken (documented in ~/AGENTS.md) — never
run `flutter build apk` on the VM. On the PC:

```powershell
# 1. Pull first and confirm the tip
git pull
git rev-parse HEAD   # must match the pushed tip before building

# 2. Clean stale intermediates (paths with spaces reuse old kernels)
Remove-Item -Recurse -Force build\app\intermediates\flutter, build\app\intermediates\assets

# 3. Build (point at the deployed API server, or omit for demo mode)
flutter build apk --release --dart-define API_BASE_URL=https://api.co-ride.example
```

## Push notifications (FCM only)

The server sends FCM notifications on new requests, acceptance/decline
and new chat messages, via `firebase-admin` only. Setup (server side):

1. Create a Firebase project — used ONLY for Cloud Messaging.
2. Create a service account, download its JSON, and point
   `FIREBASE_SERVICE_ACCOUNT_PATH` at it in `backend/.env`
   (never commit the JSON; see `backend/README.md`).
3. The app registers its FCM token with `POST /devices/register-token`.

No Firestore, no Firebase Auth, no Firebase Storage anywhere in CO-Ride.

## Security

See SECURITY.md — threat model, what is enforced where, profile gating,
package rules, and the production checklist. Summary: phone OTP mandatory,
masked numbers, coarse geo only, exact pickup after acceptance only,
rate limits client + server, sessions in secure storage only, no secrets
committed.
