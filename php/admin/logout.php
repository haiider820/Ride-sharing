<?php
/** End the admin session. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/audit.php';

$admin = admin_user();
if ($admin !== null) {
    admin_audit('admin.logout', 'user', $admin['id'], (string) $admin['email'], (int) $admin['id']);
}
$_SESSION = [];
if (ini_get('session.use_cookies')) {
    $params = session_get_cookie_params();
    setcookie(
        session_name(),
        '',
        time() - 42000,
        $params['path'],
        $params['domain'],
        (bool) $params['secure'],
        (bool) $params['httponly']
    );
}
session_destroy();
header('Location: login.php');
exit;
