# CO-Ride

CO-Ride is a carpool and ride-matching app. A traveller posts a trip status
("Going to Rawalpindi tomorrow at 3 PM"), other travellers heading the same
way request to join, and once the poster accepts, the two chat, confirm the
details, and travel together. A trip can carry a companion, a package, or
both.

The project ships as two parts:

- **`lib/`** — the Flutter app (this repository root).
- **`php/`** — the backend: a plain PHP JSON API and an admin web app on
  MySQL. No framework, no package manager.

## Features

- **Email/password accounts** with JWT access + refresh sessions stored in
  secure storage.
- **Profile gating** — posting and requesting unlock after the profile is
  complete (name and city).
- **Trip feed** with filters for destination, origin and date window.
- **Companion and package requests** with a request → accept/decline →
  chat flow; chats open only after acceptance.
- **Fare negotiation** — the poster can ask a fare for the trip and a
  companion or package sender can offer one with the request. The detail
  screen shows the asking fare, the server estimate and any offer.
- **Unread chat badges** on the Chats tab, the chat list and each ride, so
  a new message is never missed.
- **Upfront fares** computed server-side from an editable pricing rule
  (base fare, per-km, per-minute, minimum, vehicle multipliers, peak/night
  surge and platform commission), with an even split across companions.
- **Payments and receipts** — cash and wallet payments, tips, and card
  payments recorded as a request (no card gateway is connected). Wallet
  withdrawals and payment history are built in.
- **Driver onboarding and verification** with an in-app application,
  admin approval, and an earnings dashboard.
- **Smart requests** with a 24-hour timer, server-side expiry, and cancel
  with a reason.
- **Safety** — SOS alerts with a public live-share link, and an admin
  queue for them.
- **In-app OpenStreetMap map** — Nominatim place search, OSRM driving
  route and live positions for both parties while a ride is active. No
  Google Maps SDK or API key.
- **Photo uploads** — profile avatars and driver documents are picked from
  the device and stored in MySQL, then served by the API (avatars public,
  documents owner/admin only).
- **Two-way ratings and reviews**, reports and blocking.
- **In-app admin dashboard** (admin accounts only): users, drivers, rides,
  reports, SOS alerts, payments and fare rules.

Deliberately not included: push notifications (FCM), masked phone calls,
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

Without configuration the app runs on a seeded demo backend so the whole UI
works with no server. To use the real API, pass its URL at build time:

```sh
flutter run --dart-define=API_BASE_URL=http://localhost:8000
```

## Running the backend

Requirements: PHP 8.1+ with `pdo_mysql`, MySQL 8, and Apache (or any web
server with PHP).

```sh
mysql -e "CREATE DATABASE co_ride CHARACTER SET utf8mb4;"
mysql co_ride < php/schema.sql
cp php/config.example.php php/config.php   # set DB credentials + JWT secret
php -S localhost:8000 -t php/api             # local dev server
```

On a server, Apache serves `php/api` (JSON API) and `php/admin` (admin web
app) from the same MySQL database. Database, endpoint and deployment
details are in [`php/README.md`](php/README.md).


## Project layout

```
lib/
  main.dart                 app entry + named routes
  theme/co_ride_theme.dart  CO-Ride palette
  core/                     validation, security helpers, pinned TLS
                            certificate, fare-split maths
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
                            driver, admin, map
php/
  config.example.php        DB credentials + JWT secret template
  schema.sql                MySQL schema
  api/                      plain PHP JSON API (one file per endpoint)
  admin/                    server-rendered admin web app
test/                       unit and widget tests
SECURITY.md                 security notes and production checklist
```

## Design

The UI uses the Haider design kit (`haider_ui`): a dark theme by default,
Plus Jakarta Sans typography, a 4/8/12/16/24/32/48 spacing scale, road
orange as the primary colour and sky blue as the accent on a deep
slate-indigo background.

## Security

See [SECURITY.md](SECURITY.md). In short: passwords are stored as bcrypt
hashes, sessions live in secure storage, contact details are masked for
other users, the server enforces every permission (profile gate, ownership,
blocks, rate limits, admin role), and no secrets are committed.
