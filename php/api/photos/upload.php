<?php
/**
 * Upload an image (avatar or driver document). Multipart form data:
 *   file=<image>, kind=avatar|driver_id|driver_licence
 * The bytes are stored in MySQL and served by photos/get.php.
 *
 * Abuse bounds (upload is a cold path, so one aggregate count is fine):
 * 20 uploads/hour/user, at most 50 stored files and 64 MB per user,
 * 5 MB per image. Without these, one account could bloat the database
 * with unlimited 5 MB rows.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$kind = (string) ($_POST['kind'] ?? 'avatar');
if (!in_array($kind, ['avatar', 'driver_id', 'driver_licence'], true)) {
    json_error('validation', 'Invalid upload kind.', 422);
}
rate_limit('photo_upload:' . $user['id'], 20, 3600);
$file = $_FILES['file'] ?? null;
if (!is_array($file) || ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
    json_error('validation', 'Choose an image to upload.', 422);
}
if ((int) $file['size'] > 5 * 1024 * 1024) {
    json_error('validation', 'Image must be under 5 MB.', 422);
}
$mime = (new finfo(FILEINFO_MIME_TYPE))->file($file['tmp_name']);
$allowed = ['image/jpeg', 'image/png', 'image/webp'];
if (!in_array($mime, $allowed, true)) {
    json_error('validation', 'Only JPEG, PNG or WebP images are allowed.', 422);
}
$data = file_get_contents($file['tmp_name']);
if ($data === false || getimagesizefromstring($data) === false) {
    json_error('validation', 'That file is not a valid image.', 422);
}
$usage = fetch_one(
    'SELECT COUNT(*) AS files, COALESCE(SUM(size_bytes), 0) AS bytes
     FROM files WHERE owner_id = ?',
    [(int) $user['id']]
);
if ((int) $usage['files'] >= 50
    || (int) $usage['bytes'] + strlen($data) > 64 * 1024 * 1024) {
    json_error(
        'validation',
        'Upload limit reached for this account. Contact support.',
        422
    );
}

$stmt = db()->prepare(
    'INSERT INTO files (owner_id, kind, mime, bytes, size_bytes) VALUES (?, ?, ?, ?, ?)'
);
$stmt->bindValue(1, (int) $user['id'], PDO::PARAM_INT);
$stmt->bindValue(2, $kind);
$stmt->bindValue(3, $mime);
$stmt->bindValue(4, $data, PDO::PARAM_LOB);
$stmt->bindValue(5, strlen($data), PDO::PARAM_INT);
$stmt->execute();
$id = (int) db()->lastInsertId();
$url = '/photos/get.php?id=' . $id;

if ($kind === 'avatar') {
    update_row('users', (int) $user['id'], ['photo_url' => $url]);
} elseif ($kind === 'driver_id') {
    update_row('users', (int) $user['id'], ['id_doc_url' => $url]);
} else {
    update_row('users', (int) $user['id'], ['licence_doc_url' => $url]);
}

json_success(['id' => (string) $id, 'url' => $url], 201);
