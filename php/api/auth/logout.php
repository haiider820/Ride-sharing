<?php
/**
 * Sign out: revoke refresh token(s) server-side.
 *
 * Body: {refresh_token} revokes that token and its whole rotation family
 * (this device). {all_devices: true} with a valid access token revokes
 * every refresh token the user holds. Unknown/absent tokens still return
 * ok, so logout never fails and reveals nothing.
 *
 * Note: access tokens are stateless JWTs and stay valid until they
 * expire (ACCESS_TTL, 30 min); there is no denylist. Revoking the
 * refresh chain is what actually ends the session.
 */
declare(strict_types=1);

require_once __DIR__ . '/token_lib.php';

require_method('POST');

$body = request_body();
$revoked = 0;

if (!empty($body['all_devices'])) {
    $user = require_auth();
    $revoked = revoke_all_refresh_tokens((int) $user['id']);
    json_success(['message' => 'Signed out on all devices.', 'revoked' => $revoked]);
}

$raw = (string) ($body['refresh_token'] ?? '');
if ($raw !== '') {
    $stored = fetch_one(
        'SELECT * FROM refresh_tokens WHERE token_hash = ?',
        [hash('sha256', $raw)]
    );
    if ($stored !== null) {
        // Revoke the family when known (rotated rows included), else the
        // single presented token.
        if (!empty($stored['family_id'])) {
            $revoked = q(
                'DELETE FROM refresh_tokens WHERE family_id = ? AND user_id = ?',
                [$stored['family_id'], (int) $stored['user_id']]
            )->rowCount();
        } else {
            $revoked = q(
                'DELETE FROM refresh_tokens WHERE id = ?',
                [$stored['id']]
            )->rowCount();
        }
    }
}

json_success(['message' => 'Signed out.', 'revoked' => $revoked]);
