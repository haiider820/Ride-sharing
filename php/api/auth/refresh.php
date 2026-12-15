<?php
/** Exchange a refresh token for a new access token (rotating the refresh). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$body = request_body();
$raw = (string) ($body['refresh_token'] ?? '');
if ($raw === '') {
    json_error('validation', 'refresh_token is required.', 422);
}

$hash = hash('sha256', $raw);
$stored = fetch_one(
    'SELECT * FROM refresh_tokens WHERE token_hash = ? AND expires_at > NOW()',
    [$hash]
);
if ($stored === null) {
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}
$user = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $stored['user_id']]);
if ($user === null) {
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}
// Rotate: the old token can never be used twice.
q('DELETE FROM refresh_tokens WHERE id = ?', [$stored['id']]);

json_success(issue_tokens($user));
