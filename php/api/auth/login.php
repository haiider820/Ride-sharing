<?php
/** Sign in with email + password. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$body = request_body();
$email = normalise_email((string) ($body['email'] ?? ''));
$password = (string) ($body['password'] ?? '');

if (!is_valid_email($email)) {
    json_error('validation', 'Enter a valid email address.', 422);
}
rate_limit('login:' . ($_SERVER['REMOTE_ADDR'] ?? 'cli') . ':' . $email, 10, 900);

$user = fetch_one('SELECT * FROM users WHERE email = ?', [$email]);
if ($user === null || !password_verify($password, (string) $user['password_hash'])) {
    // Same message for unknown email and wrong password: no account
    // enumeration from this endpoint.
    json_error('invalid_credentials', 'Incorrect email or password.', 401);
}

json_success(issue_tokens($user));
