<?php
/** Block a user: neither side sees the other's statuses or requests. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$blockedId = body_id($body, 'blocked_id');
if ($blockedId === (int) $user['id']) {
    json_error('validation', 'You cannot block yourself.', 400);
}
if (fetch_one('SELECT id FROM users WHERE id = ?', [$blockedId]) === null) {
    json_error('not_found', 'User not found.', 404);
}
$existing = fetch_one(
    'SELECT id FROM blocks WHERE blocker_id = ? AND blocked_id = ?',
    [(int) $user['id'], $blockedId]
);
if ($existing === null) {
    insert_row('blocks', [
        'blocker_id' => (int) $user['id'],
        'blocked_id' => $blockedId,
    ]);
}
json_success(['message' => 'User blocked.'], 201);
