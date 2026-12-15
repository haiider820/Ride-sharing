# CO-Ride — App Brief (RECIPES.md §7, DESIGN.md Rule 10)

## 0. Research summary (Rule 10 — what was looked at, 2026-12-07)

### Apps studied

1. **BlaBlaCar** (carpool marketplace, 100M+ downloads)
   - Sources: https://appmus.com/software/blablacar?platform=windows,
     https://axiobench.com/best/carpool-software/,
     https://androidpot.net/apps/blablacar-apk
   - Structure: search-first home (origin, destination, date), published rides as a
     list with price per seat, driver profile + ratings before booking, in-app chat
     to agree a meeting point, seat-level inventory (partial occupancy).
   - Theme: light, green brand, lots of white cards, map on search.
   - Motion/personality: minimal mascot; trust comes from verified profiles and
     review summaries, not animation.
   - What users like: seat-level matching, in-app coordination, community trust
     signals. Complaints: inventory depends on who posted; thin coverage off-peak.

2. **inDrive** (ride-hailing, biggest in Pakistan — 100M+ downloads, 4.8 on Play)
   - Sources: https://mygsm.com.pk/posts/214/indrive-app-pakistan-download-2026,
     https://tourscope.pk/blog/uber-careem-taxis-pakistan-cities
   - Structure: pickup + destination, rider names a fare, drivers accept or
     counter, rider picks a driver by rating/car/distance. Intercity service links
     200+ cities (Lahore–Islamabad, Karachi–Hyderabad).
   - Theme: dark-ish green brand, price-first cards, driver choice is the hero.
   - What users like: fare negotiation, choosing your own driver, works in small
     towns. Safety toolkit: share trip with family, in-app support chat.
   - Lesson for CO-Ride: in Pakistan, **the rider choosing the companion** (not an
     algorithm assigning one) is the trusted pattern — CO-Ride copies that choice,
     but for companions, not hired drivers.

3. **Careem / Uber (Pakistan, exited)**
   - Source: https://tourscope.pk/blog/uber-careem-taxis-pakistan-cities
   - Uber closed its Pakistan app in April 2024; Careem ended ride-hailing on
     18 July 2025. Both were algorithm-assigned, fixed-fare, driver/passenger
     roles baked in.
   - Lesson: the fixed-role, dispatch model left Pakistan. CO-Ride deliberately
     does **not** bake driver/passenger roles in — anyone can post a status,
     anyone can request to join. That gap is the product.

4. **Yango** (launched Punjab 2023, Karachi Dec 2023)
   - Source: https://tourscope.pk/blog/uber-careem-taxis-pakistan-cities
   - Structure: classic Uber-style dispatch, fixed fare, live tracking.
   - Lesson: dispatch + live tracking is what a hired ride needs; a shared
     intercity trip needs status + request + chat instead. CO-Ride keeps live
     location strictly opt-in and only after acceptance.

### What is common in 3+ apps (user expectation — keep)

- Search by origin / destination / date is the front door.
- Profile + rating visible **before** you commit to travelling with someone.
- In-app chat to confirm the exact meeting point (never in the public listing).
- Share-trip-with-family safety feature.
- Fare/cost split shown up front, not negotiated in the car.

### What CO-Ride does differently (differentiator)

- **Status-first, not search-first.** The home feed is a live list of people
  going somewhere ("Going to Rawalpindi tomorrow at 3 PM"), like a status feed —
  not a search box that returns empty when nobody posted.
- **No driver/passenger roles.** A poster may or may not have a vehicle.
- **Privacy by design:** the feed shows a general area/landmark only; the exact
  pickup point and phone number appear only after a request is accepted.
- **Own living thing:** an animated route-line (road with a moving pin), not a
  copied blob/mascot.

### What was deliberately NOT copied

- BlaBlaCar's bus-ticket marketplace, price-per-seat booking and in-app payments
  (Phase 3 at most; MVP is free matching only).
- inDrive's fare-negotiation/counter-offer flow (CO-Ride fare-split is a simple
  toggle, agreed in chat).
- Uber/Careem's dispatch model, surge pricing, driver/passenger roles.
- Any brand colours, logos, mascots, layouts or copy from these apps.
- No invented claims, user counts or ratings anywhere in the app (Rule 11).

## 1. App ka kaam (1 line)

Post a trip status, find companions heading the same way, travel together.
A ride can carry a person, a package, or both.

## 1a. Additions (2026-12-07, Haider)

**Profile gating.** Sign in → profile setup (name + city) is mandatory
before Post Status and Request to Join unlock. The
feed stays visible before that as a read-only preview (demo/seeded
statuses). Locked buttons redirect to the "Complete your profile" screen;
completing the profile unlocks both immediately, no restart. Enforced in
the repository, in the UI, AND on the PHP API (status and request creation
rejected with 403 when the profile is incomplete), covered by tests.

**Ride Share badge.** Every status card carries a "Ride Share" chip at
top (icon + text, no emoji). `RideStatus.postType` (currently `rideShare`)
+ `tags` leave room for later post types; no status is assumed to be a
companion request.

**Package support (simplest model).** A status can also carry a package:
`RideStatus.acceptsPackage: bool` (poster sets "Also willing to carry a
package? Yes/No" on Post Status) + a short package-terms note. A request
is `companion` or `package` (`RideRequest.requestType`); a package request
carries a description, approximate size/weight and a drop-off contact.
"Package OK" indicator (icon + text, no emoji) on cards where
`acceptsPackage` is true; incoming requests label companion vs package.
Same request → accept → chat flow; poster has final say in both. The
package's exact pickup/drop is shared in chat only after acceptance, like
a person's pickup point. Package rules (contents declaration - no cash,
valuables or illegal items - weight limits, fragile handling, liability)
are enforced by the app and the API.

**Backend.** Plain PHP + MySQL (no framework, no Composer): a JSON API for
the app and a server-rendered admin web app, in `php/`. See
php/README.md; the app talks to it via `--dart-define API_BASE_URL`
(demo backend when unset). Maps are OpenStreetMap-based.

## 2. Personality (3 words)

Calm, road-wise, trustworthy.

## 3. Palette (Rule 4 — distinct from the 4 locked apps)

| | Hex | Role |
|---|---|---|
| Background | `#12102B` | deep slate-indigo (not navy, not sea, not green-teal, not warm charcoal) |
| Primary | `#FF8A3D` | road orange — the colour of a highway sunset / a marker pin |
| Accent | `#7DD3FC` | sky — the open road ahead |
| Body text | `#E2E8F0` | kit standard |
| Muted text | `#94A3B8` | kit standard |
| Success / warning / danger | `#4ADE80` / `#FBBF24` / `#FB7185` | kit standard, state only |

Contrast (WCAG, checked in `test/palette_contrast_test.dart`):
primary vs background, accent vs background, body/muted vs background and
vs surface/surfaceHigh — all 4.5+.

## 4. Zinda cheez (Rule 9 — CO-Ride's own, not a starter copy)

**Animated route-line** (`lib/widgets/route_line.dart`, CustomPainter):
a dashed road curving across the view with a moving pin/dot travelling
along it. States: idle (slow drift), waiting (pin pauses, pulses),
success (pin arrives, small ring). Used on splash + empty states only.
Hero screens get exactly this one living thing; work screens get none.

## 5. Screens (hero vs work, one job + one primary button each)

| # | Screen | Type | One job | Primary button |
|---|---|---|---|---|
| 1 | Splash | hero | show the route-line while the app gets ready | (none — auto) |
| 2 | Onboarding | hero | explain the idea in 3 steps | Get started |
| 3 | Login (phone OTP) | hero | enter phone, get OTP | Send code |
| 4 | OTP entry | hero | enter the 6-digit code | Verify & continue |
| 5 | Home feed | work | browse live statuses | Post a status |
| 6 | Post status | work | publish one trip status | Post status |
| 7 | Status detail | work | decide whether to request | Request to join |
| 8 | My requests | work | track sent requests | (row tap → chat when accepted) |
| 9 | Incoming requests | work | accept or decline | Accept / Decline (per row) |
| 10 | Chat list | work | pick a conversation | (row tap) |
| 11 | Chat | work | confirm pickup + cost split | Send |
| 12 | Profile (own / others) | work | see identity, rating, trips | Edit profile / Report |
| 13 | Edit profile / verification | work | keep identity true | Save |
| 14 | Rate & review | work | rate a finished trip | Submit rating |
| 15 | Settings | work | notifications, privacy, blocked users | Save |
| 16 | Report / block | work | report or block a user | Submit report / Block |

Hero number: **spots left** on a status (e.g. "2 spots left"); on the home
feed the hero number is the count of live statuses near you. One per screen.

## 6. Hero number

Spots left per status; live-status count on the feed. One per screen, 40 sp.
