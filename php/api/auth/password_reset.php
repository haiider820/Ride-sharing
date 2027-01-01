<?php
/**
 * Set a new password from a reset token. Consumes the token, kills any
 * other outstanding reset tokens, and revokes every refresh token so
 * existing sessions cannot outlive the reset.
 */
declare(strict_types=1);

require_once __DIR__ . '/token_lib.php';

require_method('POST');
rate_limit('pw_reset:' . ($_SERVER['REMOTE_ADDR'] ?? 'cli'), 10, 900);

$body = request_body();
$raw = trim((string) ($body['token'] ?? ''));
$password = (string) ($body['new_password'] ?? $body['password'] ?? '');

if (!is_valid_password($password)) {
    json_error('validation', 'Password must be 8-128 characters.', 422);
}

try {
    $token = auth_token_find($raw, 'password_reset');
} catch (Throwable $e) {
    error_log('password_reset lookup failed: ' . $e->getMessage());
    $token = null;
}
if ($token === null) {
    json_error('invalid_token', 'This reset link is invalid or has expired.', 400);
}

$userId = (int) $token['user_id'];
auth_token_consume((int) $token['id']);
q(
    'UPDATE auth_tokens SET used_at = NOW()
     WHERE user_id = ? AND purpose = ? AND used_at IS NULL',
    [$userId, 'password_reset']
);
q(
    'UPDATE users SET password_hash = ? WHERE id = ?',
    [password_hash($password, PASSWORD_BCRYPT), $userId]
);
revoke_all_refresh_tokens($userId);

json_success(['message' => 'Password updated. Sign in with your new password.']);
