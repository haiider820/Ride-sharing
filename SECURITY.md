# CO-Ride — Security

Security is a first-class requirement for this app: people trust strangers
with real travel plans. This document states the threat model, what is
enforced where, and what still needs server-side setup before production.

## Threat model

| Threat | Defence |
|---|---|
| Fake accounts posting/requesting | Email + password accounts; profile (name + city) required before any post or request |
| Stalking via exact addresses | Feed shows general area/landmark only; exact pickup only in chat after acceptance |
| Contact-detail harvesting | Contact details are masked everywhere except the owner and an accepted chat |
| Spam / mass posting | Client rate limits (3 statuses/day, 5 requests/hour) + the same limits enforced in the PHP API |
| Impersonation / fake ratings | Ratings only move through real reviews, one per ride per reviewer, only for matched rides |
| Harassment / no-show / unsafe behaviour | Report categories + block (blocked users can never see or request your statuses) + SOS alerts |
| XSS / injection in notes & chat | All free text is sanitised (tags stripped, control chars removed, length-capped) and rendered as plain text only |
| Stolen session | JWT access (30 min) + refresh (7 days) in flutter_secure_storage only, wiped on logout; never in SharedPreferences or logs |
| Credential stuffing | Passwords hashed with bcrypt; generic "invalid email or password" errors |
| Privilege escalation | The admin role is checked server-side on every admin endpoint; the dashboard is only a UI |
| Wallet abuse | Balances change only through server-side payment and withdrawal logic; the client can never set a fare |
| Secrets in the repo | No API keys, passwords or service-account JSON committed (.env.example only; see below) |

## What is enforced where

### Client (this repo — verified by tests)

- `lib/core/validation.dart` — email and password rules, future departure
  (≤ 30 days), companion limit 1–6, place names (letters only),
  message/note length caps, package description + weight (0.1–30 kg).
- `lib/core/security.dart` — contact-detail masking, `RateLimiter`
  (3 statuses/day, 5 requests/hour), coarse geo rounding.
- `lib/data/repositories.dart` (`DemoRideRepository`) — profile gating
  (an incomplete profile cannot post or request), blocked-user filtering in
  the feed, accept only while spots remain and the status is live, chat
  threads only for accepted requests, one review per ride per reviewer,
  package requests only on statuses where `acceptsPackage` is true.
- `lib/data/api_client.dart` / `lib/data/api_repository.dart` — the real
  path to the PHP API; JWT in the Authorization header, one 401
  refresh retry, 403 profile-gate and 429 rate-limit errors surfaced to
  the UI instead of silent failures.
- `lib/data/session_store.dart` — session in flutter_secure_storage only,
  expiry-checked, cleared on logout.

### Server (PHP API, MySQL — enforced in code, tested on the server)

- `php/api/lib/auth.php` — `require_complete_profile` rejects POST
  statuses and requests with 403 when the profile is incomplete;
  `require_admin` gates every admin route; suspended accounts are rejected
  on every authenticated call; blocked users are filtered out of the feed
  server-side.
- `php/api/lib/jwt.php` + `password_hash()` (bcrypt) for credentials and
  short-lived signed tokens.
- `php/api/*` — rate limits (3 statuses/day, 5 requests/hour) stored in
  MySQL; input validation on every endpoint (email, future departure,
  companion limit 1–6, message caps, package declaration for package
  requests); a request is readable only by its poster and requester; a
  chat is readable only by its 2 participants after acceptance; reviews
  one per ride per reviewer, only for matched rides; a report is writable
  by the reporter only; status auto-expiry (cron on the server);
  server-computed fares only.
- Client limits alone are never the whole defence.

## Profile gating

Flow: sign in → profile setup (name and city) → features unlock. The feed
is readable before that as a read-only preview, but Post Status and
Request to Join are locked in the UI (tap → redirect to the "Complete your
profile" screen) AND rejected by the repository and by the PHP API
(403). Completing the profile unlocks both immediately, no restart.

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
5. **Payment.** Any cost split for a parcel is agreed in chat, exactly like
   a passenger fare split. No cash is carried for the parcel itself — see
   rule 1.
6. **Liability.** CO-Ride is a matching app, not a courier. The carrier
   accepts a parcel at their own discretion; the sender is responsible
   for packing it so it survives a car boot.

## Payments

Fares are always computed server-side from the stored pricing rule. Cash
and wallet payments settle fully; card payments are recorded as a pending
intent because no card gateway is integrated. Wallet balances are only
changed by the server's payment and withdrawal logic, never by the client.

## Privacy by design

- No exact home address is ever required. Origin/destination default to a
  general area or landmark.
- Origin/destination geo is coarse only (rounded to ~1 km) in list queries.
- Contact details are masked until a request is accepted; the full details
  are visible only inside the accepted chat.
- Share-trip-with-trusted-contact shares destination + time + poster name
  only; SOS live share publishes trip progress, not location.
- Gender preference is an optional, user-controlled filter.

## Secrets

- No API keys, passwords, service-account JSON or keystores are committed.
- `php/config.example.php` documents the only backend variables; real
  values live in `php/config.php` (gitignored) on the server only. The
  Flutter app has no secrets at all.
- Admin credentials are created on the server and never shipped in the app.
- Never paste a secret into chat, logs or tests.

## What still needs doing before production

1. Provision a managed database and set the DB credentials + a strong
   JWT secret in `php/config.php`.
2. Serve the API and admin app behind HTTPS with a reverse proxy.
3. Schedule the status-expiry job on a cron.
4. Connect a card gateway if card payments should settle automatically.
5. Rotate any key that was ever pasted in chat or committed by mistake.
