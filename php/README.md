# CO-Ride backend (plain PHP + MySQL)

No framework, no Composer, no package manager. Only PHP's built-in
extensions (`pdo_mysql`, `openssl`, `json`, `curl`, `session`) and MySQL.

```
php/
  config.example.php   copy to config.php and fill in DB credentials + JWT secret
  schema.sql           MySQL schema (run once on a fresh database)
  api/                 JSON API the Flutter app calls (one file per endpoint)
    db.php             PDO connection + query helpers
    lib/               jwt, auth, response, validate, geo, pricing, rate limits
  admin/               server-rendered admin web app (session login, CSRF)
```

## Setup

```sh
mysql -e "CREATE DATABASE co_ride CHARACTER SET utf8mb4;"
mysql co_ride < php/schema.sql
cp php/config.example.php php/config.php   # then edit it
php -S localhost:8000 -t php/api           # local dev
```

On the server, Apache serves `php/api` and `php/admin` with `php/config.php`
kept outside both web roots.

## HTTPS

The API and admin app are served over TLS (self-signed certificate pinned in
the Android app) on the server:

- API: `https://172.104.170.56:8446/`
- Admin: `https://172.104.170.56:8446/admin/login.php`

Apache vhost: `/etc/apache2/sites-available/co-ride-ssl.conf` (port 8446,
document root `/var/www/co-ride/api`, alias `/admin`). The certificate lives
at `/etc/ssl/certs/co-ride-selfsigned.crt`. The app pins that exact
certificate in `lib/core/api_certificate.dart` (Dart's `HttpClient` does not
apply Android's network-security-config to its own sockets). Cleartext HTTP
is disabled in the app.

## Data

Everything lives in MySQL, including uploaded images:

- `files` — avatars and driver documents as `MEDIUMBLOB`, served by
  `api/photos/get.php` (avatars public; documents owner or admin only).
- `ride_locations` — live latitude/longitude while a ride is active,
  readable only by the ride participants and cleared on completion.
- `chats.read_a_msg` / `read_b_msg` — last read message id per side, which
  drives the unread counts (message ids, not timestamps).
- `ride_statuses.asked_fare` and `ride_requests.offer_fare` — negotiated
  fares, validated as positive and capped.

## Security notes

- Every query is a PDO prepared statement.
- Passwords use `password_hash()` (bcrypt); JWTs are HMAC-SHA256 and
  verified before use.
- Admin pages use PHP sessions, CSRF tokens and `htmlspecialchars()` on
  every output.
- `config.php` holds the secrets and is gitignored.
