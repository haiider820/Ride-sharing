<?php
/** Create an account and sign in. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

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

json_success(issue_tokens($user), 201);
