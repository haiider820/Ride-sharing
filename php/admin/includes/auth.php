<?php
/**
 * Admin web app: session-based authentication.
 *
 * Separate from the API's JWT entirely: a browser session cookie
 * (HttpOnly, SameSite=Strict, Secure on HTTPS) identifies the admin. Every page includes
 * this file and calls require_admin_session().
 */
declare(strict_types=1);

require_once dirname(__DIR__, 2) . '/config.php';
require_once dirname(__DIR__, 2) . '/api/db.php';

ini_set('session.cookie_httponly', '1');
ini_set('session.cookie_samesite', 'Strict');
ini_set('session.use_strict_mode', '1');
ini_set('session.use_only_cookies', '1');
// Secure whenever the request arrived over HTTPS (directly or via a
// TLS-terminating proxy). Forcing it unconditionally would silently
// break sign-in on a plain-HTTP dev box; production behind HTTPS gets
// the flag automatically. COOKIE_SECURE in config.php overrides.
$cookieSecure = defined('COOKIE_SECURE')
    ? (bool) COOKIE_SECURE
    : ((!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
        || strtolower((string) ($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '')) === 'https');
session_set_cookie_params([
    'lifetime' => 0,
    'path' => '/',
    'secure' => $cookieSecure,
    'httponly' => true,
    'samesite' => 'Strict',
]);
session_start();

/** HTML-escape every value printed into a page. */
function e(mixed $value): string
{
    return htmlspecialchars((string) $value, ENT_QUOTES, 'UTF-8');
}

/** The signed-in admin row, or null. Re-checked against the database. */
function admin_user(): ?array
{
    $id = $_SESSION['admin_id'] ?? null;
    if ($id === null) {
        return null;
    }
    return fetch_one(
        "SELECT * FROM users WHERE id = ? AND role = 'admin' AND is_suspended = 0",
        [(int) $id]
    );
}

function require_admin_session(): array
{
    $user = admin_user();
    if ($user === null) {
        header('Location: login.php');
        exit;
    }
    return $user;
}
