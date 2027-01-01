<?php
/**
 * Ask for a password-reset email. Always returns the same ok response,
 * whether or not the address has an account (no enumeration). The token
 * is single-use, hashed at rest, and expires in 1 hour.
 */
declare(strict_types=1);

require_once __DIR__ . '/token_lib.php';

require_method('POST');

$body = request_body();
$email = normalise_email((string) ($body['email'] ?? ''));
rate_limit(
    'pw_reset_req:' . ($_SERVER['REMOTE_ADDR'] ?? 'cli') . ':' . hash('sha256', $email),
    5,
    3600
);

if (is_valid_email($email)) {
    try {
        $user = fetch_one('SELECT * FROM users WHERE email = ?', [$email]);
        if ($user !== null && !(int) $user['is_suspended']) {
            $raw = auth_token_issue((int) $user['id'], 'password_reset', 3600);
            // False when mail is unconfigured; the response must not
            // change either way.
            send_password_reset_email($user, $raw);
        }
    } catch (Throwable $e) {
        // Missing migration / mail failure: still the same response.
        error_log('password_reset_request failed: ' . $e->getMessage());
    }
}

json_success([
    'message' => 'If an account exists for that email, a reset link is on its way.',
]);
