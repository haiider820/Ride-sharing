<?php
/**
 * Serve an uploaded image. Avatars are public; driver documents are
 * readable only by their owner or an admin (API token or admin session).
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$id = query_id();
$file = fetch_one('SELECT * FROM files WHERE id = ?', [$id]);
if ($file === null) {
    json_error('not_found', 'Image not found.', 404);
}

if ($file['kind'] !== 'avatar') {
    $allowed = false;
    $user = current_user();
    if ($user !== null) {
        $allowed = (int) $user['id'] === (int) $file['owner_id']
            || $user['role'] === 'admin';
    }
    if (!$allowed) {
        // The admin web app authenticates with a PHP session, not a JWT.
        if (session_status() === PHP_SESSION_NONE) {
            ini_set('session.cookie_httponly', '1');
            ini_set('session.cookie_samesite', 'Strict');
            session_start();
        }
        $adminId = $_SESSION['admin_id'] ?? null;
        if ($adminId !== null) {
            $allowed = fetch_one(
                "SELECT id FROM users WHERE id = ? AND role = 'admin'",
                [(int) $adminId]
            ) !== null;
        }
    }
    if (!$allowed) {
        json_error('forbidden', 'Not your document.', 403);
    }
}

header('Content-Type: ' . $file['mime']);
header('Content-Length: ' . (string) $file['size_bytes']);
header('X-Content-Type-Options: nosniff');
header('Cache-Control: ' . ($file['kind'] === 'avatar' ? 'public, max-age=86400' : 'private, max-age=3600'));
echo $file['bytes'];
exit;
