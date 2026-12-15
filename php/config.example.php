<?php
/**
 * Shared configuration for the CO-Ride PHP API and the admin web app.
 *
 * Copy this file to config.php and fill in real values. config.php is
 * gitignored and lives outside the web roots, so it is never served.
 */
declare(strict_types=1);

// --- Database (MySQL only) ------------------------------------------------
define('DB_HOST', '127.0.0.1');
define('DB_NAME', 'co_ride');
define('DB_USER', 'co_ride');
define('DB_PASS', 'change-me');

// --- Sessions ------------------------------------------------------------
// Long random string: openssl rand -hex 32
define('JWT_SECRET', 'change-me-to-a-long-random-secret');
define('ACCESS_TTL', 1800);        // access token: 30 minutes
define('REFRESH_TTL', 604800);     // refresh token: 7 days

// --- App ----------------------------------------------------------------
define('CURRENCY', 'PKR');

// Driver documents live outside the web root.
define('UPLOADS_DIR', __DIR__ . '/uploads/driver_docs');

// Identifies this deployment to OpenStreetMap services (required by their
// usage policy).
define('APP_USER_AGENT', 'CO-Ride/1.0 (admin@co-ride.app)');

// --- Admin account (created by seed.php) ---------------------------------
define('ADMIN_NAME', 'CO-Ride Admin');
define('ADMIN_EMAIL', 'admin@example.com');
define('ADMIN_PASSWORD', 'change-me');
define('ADMIN_CITY', 'Lahore');
