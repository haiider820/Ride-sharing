<?php
/**
 * Exchange a refresh token for a new access token (rotating the refresh).
 *
 * Reuse detection: rotated-out tokens stay on record (rotated_at set,
 * family_id shared by the whole chain). Presenting one again after a
 * short grace window is treated as token theft - every refresh token
 * the user holds is revoked, forcing a fresh sign-in everywhere. The
 * grace window covers the benign race where two in-flight requests
 * present the same token (the app also single-flights refresh now).
 *
 * Pre-migration databases (no family columns yet) keep the old
 * delete-on-rotate behaviour, so this file is safe to deploy first.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');
// Generous: many users share one carrier-NAT address in Pakistan.
rate_limit('refresh:' . ($_SERVER['REMOTE_ADDR'] ?? 'cli'), 600, 3600);

$body = request_body();
$raw = (string) ($body['refresh_token'] ?? '');
if ($raw === '') {
    json_error('validation', 'refresh_token is required.', 422);
}

$hash = hash('sha256', $raw);
$stored = fetch_one('SELECT * FROM refresh_tokens WHERE token_hash = ?', [$hash]);
if ($stored === null) {
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}
$userId = (int) $stored['user_id'];
$hasFamilyCols = array_key_exists('rotated_at', $stored);

if ($hasFamilyCols && !empty($stored['rotated_at'])) {
    $rotatedAgo = time() - (int) strtotime((string) $stored['rotated_at']);
    if ($rotatedAgo > 30) {
        // A token that was already exchanged came back: assume theft.
        q('DELETE FROM refresh_tokens WHERE user_id = ?', [$userId]);
        error_log('refresh token reuse detected for user ' . $userId . '; all tokens revoked');
    }
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}
if (strtotime((string) $stored['expires_at']) <= time()) {
    q('DELETE FROM refresh_tokens WHERE id = ?', [$stored['id']]);
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}

$user = fetch_one('SELECT * FROM users WHERE id = ?', [$userId]);
if ($user === null) {
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}

if (!$hasFamilyCols) {
    // Old schema: rotate by deleting, exactly as before.
    q('DELETE FROM refresh_tokens WHERE id = ?', [$stored['id']]);
    json_success(issue_tokens($user));
}

$familyId = !empty($stored['family_id'])
    ? (string) $stored['family_id']
    : bin2hex(random_bytes(16));
// Claim the rotation atomically: only one concurrent request may win.
$claimed = q(
    'UPDATE refresh_tokens SET rotated_at = NOW(), family_id = ?
     WHERE id = ? AND rotated_at IS NULL',
    [$familyId, $stored['id']]
)->rowCount();
if ($claimed === 0) {
    json_error('invalid_refresh', 'Refresh token not recognised.', 401);
}

$tokens = issue_tokens($user);
// issue_tokens() lives in lib/auth.php (not editable here) and inserts
// without a family; stamp the new row into this chain by its hash.
$newRow = fetch_one(
    'SELECT id FROM refresh_tokens WHERE token_hash = ?',
    [hash('sha256', (string) $tokens['refresh_token'])]
);
if ($newRow !== null) {
    q(
        'UPDATE refresh_tokens SET family_id = ? WHERE id = ?',
        [$familyId, $newRow['id']]
    );
    q(
        'UPDATE refresh_tokens SET replaced_by_id = ? WHERE id = ?',
        [$newRow['id'], $stored['id']]
    );
}
// Opportunistic prune: long-dead rows for this user only.
q(
    'DELETE FROM refresh_tokens
     WHERE user_id = ? AND expires_at < DATE_SUB(NOW(), INTERVAL 7 DAY)',
    [$userId]
);

json_success($tokens);
