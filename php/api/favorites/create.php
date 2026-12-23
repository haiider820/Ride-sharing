<?php
/** Add a rider or driver to your favourites (idempotent). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
rate_limit('favorite:' . $user['id'], 60, 3600);

$body = request_body();
$targetId = body_id($body, 'favorite_user_id');
if ($targetId === (int) $user['id']) {
    json_error('validation', 'You cannot favourite yourself.', 400);
}
if (fetch_one('SELECT id FROM users WHERE id = ?', [$targetId]) === null) {
    json_error('not_found', 'User not found.', 404);
}
$existing = fetch_one(
    'SELECT id FROM favorites WHERE user_id = ? AND favorite_user_id = ?',
    [(int) $user['id'], $targetId]
);
if ($existing === null) {
    insert_row('favorites', [
        'user_id' => (int) $user['id'],
        'favorite_user_id' => $targetId,
    ]);
}
json_success(['favorited' => true, 'user_id' => (string) $targetId], 201);
