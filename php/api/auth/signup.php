<?php
/** Create an account and sign in. */
declare(strict_types=1);

require_once __DIR__ . '/token_lib.php';

require_method('POST');
rate_limit('signup:' . ($_SERVER['REMOTE_ADDR'] ?? 'cli'), 10, 3600);

$body = request_body();
$name = input_str($body, 'name');
$email = input_str($body, 'email');
$password = (string) ($body['password'] ?? '');

if (!valid_display_name($name)) {
    json_error('validation', 'Name can only contain letters, spaces and hyphens (2-50 characters).', 422);
}
if (!is_valid_email($email)) {
    json_error('validation', 'Enter a valid email address.', 422);
}
if (!is_valid_password($password)) {
    json_error('validation', 'Password must be 8-128 characters.', 422);
}
$email = normalise_email($email);

if (fetch_one('SELECT id FROM users WHERE email = ?', [$email]) !== null) {
    json_error('email_taken', 'An account with this email already exists.', 409);
}

$gender = (string) ($body['gender'] ?? '');
if ($gender !== '' && !in_array($gender, ['male', 'female', 'other'], true)) {
    json_error('validation', 'Invalid gender.', 422);
}

$id = insert_row('users', [
    'name' => $name,
    'email' => $email,
    'password_hash' => password_hash($password, PASSWORD_BCRYPT),
    'gender' => $gender !== '' ? $gender : null,
]);
$user = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);

// Best-effort email verification: mint + mail a 7-day token. Login is
// NOT gated on it, and a missing migration or unconfigured mailer must
// never break signup.
try {
    $verifyToken = auth_token_issue((int) $user['id'], 'email_verify', 7 * 86400);
    send_verification_email($user, $verifyToken);
} catch (Throwable $e) {
    error_log('signup verification email skipped: ' . $e->getMessage());
}

json_success(issue_tokens($user), 201);
