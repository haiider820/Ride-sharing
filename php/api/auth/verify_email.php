<?php
/**
 * Email verification.
 *   GET/POST {token}  consume a verification token, set is_verified.
 *   POST {} + auth    resend the verification email to yourself.
 *
 * Verification is recorded, never gated: login and every existing flow
 * keep working for unverified (including pre-existing) accounts.
 */
declare(strict_types=1);

require_once __DIR__ . '/token_lib.php';

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
if (!in_array($method, ['GET', 'POST'], true)) {
    header('Allow: GET, POST');
    json_error('method_not_allowed', 'Use GET or POST.', 405);
}

$body = $method === 'POST' ? request_body() : [];
$raw = trim((string) ($body['token'] ?? $_GET['token'] ?? ''));

if ($raw === '') {
    // Resend path: signed-in user asking for a fresh link.
    $user = require_auth();
    rate_limit('verify_resend:' . $user['id'], 3, 3600);
    if ((int) $user['is_verified'] === 1) {
        json_success(['message' => 'Email already verified.', 'is_verified' => true]);
    }
    try {
        $token = auth_token_issue((int) $user['id'], 'email_verify', 7 * 86400);
        $sent = send_verification_email($user, $token);
    } catch (Throwable $e) {
        error_log('verify_email resend failed: ' . $e->getMessage());
        $sent = false;
    }
    json_success([
        'message' => 'Verification email sent if mail is configured.',
        'sent' => $sent,
        'is_verified' => false,
    ]);
}

rate_limit('verify_email:' . ($_SERVER['REMOTE_ADDR'] ?? 'cli'), 20, 900);
try {
    $token = auth_token_find($raw, 'email_verify');
} catch (Throwable $e) {
    error_log('verify_email lookup failed: ' . $e->getMessage());
    $token = null;
}
if ($token === null) {
    json_error('invalid_token', 'This verification link is invalid or has expired.', 400);
}

auth_token_consume((int) $token['id']);
q('UPDATE users SET is_verified = 1 WHERE id = ?', [(int) $token['user_id']]);
try {
    q(
        'UPDATE users SET email_verified_at = NOW() WHERE id = ?',
        [(int) $token['user_id']]
    );
} catch (Throwable) {
    // Column arrives with migrate_auth_sos_admin.sql; flag above is enough.
}

json_success(['message' => 'Email verified.', 'is_verified' => true]);
