# CO-Ride

CO-Ride is a ride-sharing app for Pakistan. A traveller posts a trip
("Going to Rawalpindi tomorrow at 3 PM"), people heading the same way
request a seat, and once the poster accepts, the two chat, agree on the
pickup, and travel together. A trip can carry companions, a package, or
both.

The repository contains:

- **`lib/`** - the Flutter app (repository root).
- **`php/`** - the backend: a plain PHP JSON API, a server-rendered admin
  console, and the public landing page, all on MySQL. No framework, no
  package manager.

## Features

**Accounts and profiles**
- Email/password accounts with JWT access and refresh sessions kept in
  secure storage.
- Profile gating: posting and requesting unlock once the profile is
  complete (name and city).
- Ratings and reviews, reporting and blocking.

**Trips and requests**
- Trip feed with destination, origin and date filters.
- Companion and package requests through a request, accept/decline and
  chat flow; chats open only after acceptance.
- Multiple requests per ride: the driver sees everyone asking and accepts
  who they want, and can remove a companion accepted by mistake.
- One ride at a time per person, as driver or companion, enforced by the
  server.
- Smart requests with a 24-hour timer, server-side expiry and cancellation
  with a reason.
- Full rides leave the feed; a companion who leaves frees the seat and the
  ride returns.

**Fares and payments**
- Upfront fares computed from an editable pricing rule (base fare, per-km,
  per-minute, minimum, vehicle multipliers, peak/night surge and platform
  commission), with an even split across companions.
- Fare negotiation: the poster can ask a fare, companions can offer one.
- Cash, wallet and card payments (card is recorded as a request; no card
  gateway is connected). Withdrawals require admin approval before money
  leaves a wallet.

**Drivers**
- Driver onboarding with document uploads, admin review, a verified tick
  and an earnings dashboard.

**Safety**
- SOS alerts with a live map link visible to the other party on the ride
  and to the safety team.
- Live positions and the path travelled for both parties while a ride is
  active, on an in-app OpenStreetMap map (Nominatim search, OSRM routing;
  no Google Maps SDK or API key).
- Avatars and driver documents stored in MySQL and served by the API
  (avatars public, documents owner/admin only).

**Administration**
- In-app admin dashboard for users, drivers, rides, reports, SOS, payouts
  and fare rules.
- Web console for the same operations plus driver document review and
  withdrawal decisions.

Deliberately out of scope: push notifications (FCM), masked phone calls,
and card processing through a gateway. Card payments are recorded and
settled manually.

## Running the app

Requirements: Flutter 3.35 or newer.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Without configuration the app runs on a seeded demo backend, so the whole
UI works with no server. **Demo data lives only inside that one app
process**: two phones will never see each other's rides. In this mode the
home screen shows a "Demo mode" chip and startup logs `DEMO mode`, so it
cannot be mistaken for a live build.

To use the real API, pass the server URL at build time. Never use
`localhost` for a phone: on a phone, `localhost` is the phone itself.

```sh
# Android emulator talking to the API on the same computer:
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000

# A real server (note the /api suffix used by the PHP API):
flutter run --dart-define=API_BASE_URL=https://your-server.example.com/api
```

For a release APK that two phones will use together:

```sh
flutter build apk --release --split-per-abi \
  --dart-define=API_BASE_URL=https://your-server.example.com/api
```

Both phones must show no "Demo mode" chip (or log `API mode`) before any
cross-device test. The app polls every 8 seconds while it is in the
foreground, so a ride, request, acceptance, chat message or review made on
one phone appears on the other without a manual refresh.

## Running the backend

Requirements: PHP 8.1+ with `pdo_mysql`, MySQL 8, and Apache (or any web
server with PHP).

```sh
mysql -e "CREATE DATABASE co_ride CHARACTER SET utf8mb4;"
mysql co_ride < php/schema.sql
cp php/config.example.php php/config.php   # set DB credentials + JWT secret
php -S localhost:8000 -t php/api             # local dev server
```

On a server, Apache serves `php/api` (JSON API), `php/admin` (admin web
app) and `php/public` (landing page and APK download) from the same MySQL
database. Database, endpoint and deployment details are in
[`php/README.md`](php/README.md).

## Project layout

```
lib/
  main.dart                 app entry + named routes
  theme/co_ride_theme.dart  CO-Ride palette (dark and light)
  core/                     validation, security helpers, pinned TLS
                            certificate, fare-split maths, location
  models/models.dart        app data models
  data/repositories.dart    repository interfaces + demo implementation
  data/extras_repository.dart  fares, payments, wallet, driver, SOS, admin
  data/api_client.dart      REST client (JWT, refresh retry, error mapping)
  data/api_mappers.dart     JSON <-> model mappers
  data/api_repository.dart  API implementations of the interfaces
  data/demo_seed.dart       seeded demo data
  data/session_store.dart   secure-storage session + demo auth
  providers.dart            Riverpod providers
  widgets/                  shared widgets (status card, route line, photos)
  screens/                  auth, home, status, chat, profile, extras,
                            driver, admin, map, place picker, SOS map
php/
  config.example.php        DB credentials + JWT secret template
  schema.sql                MySQL schema
  api/                      plain PHP JSON API (one file per endpoint)
  admin/                    server-rendered admin web app
  public/                   landing page and APK download
  tests/                    HTTP test passes for the API and admin app
test/                       unit and widget tests
```

## Design

The app UI uses the Haider design kit (`haider_ui`): a dark theme by
default with an optional light theme, Plus Jakarta Sans typography, a
4/8/12/16/24/32/48 spacing scale, road orange as the primary colour and
sky blue as the accent on a deep slate-indigo background.

## Security

Passwords are stored as bcrypt hashes and sessions live in secure storage.
Contact details are masked for other users, and the server enforces every
permission (profile gate, ownership, blocks, rate limits, admin role)
rather than trusting the client. Rate limits are shared in MySQL
(`rate_limits`): 3 statuses/day, 5 requests/hour, 60 chat messages/hour,
20 place lookups/hour, 5 SOS alerts/hour and 10 login attempts per 15
minutes, so reinstalling the app cannot reset them. Uploaded documents are
readable only by their owner or an admin, withdrawals require an admin
decision, and no secrets are committed to the repository.
