<?php
/** Add an emergency contact (max 5 per account). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
rate_limit('contact_add:' . $user['id'], 20, 3600);

$count = (int) fetch_val(
    'SELECT COUNT(*) FROM emergency_contacts WHERE user_id = ?',
    [(int) $user['id']]
);
if ($count >= 5) {
    json_error('limit', 'You can save up to 5 emergency contacts.', 409);
}

$body = request_body();
$name = sanitise_free_text(trim((string) ($body['name'] ?? '')), 100);
$phone = trim((string) ($body['phone'] ?? ''));
$relation = sanitise_free_text((string) ($body['relation'] ?? ''), 50);
$email = trim((string) ($body['email'] ?? ''));
if ($email !== '' && filter_var($email, FILTER_VALIDATE_EMAIL) === false) {
    json_error('validation', 'Enter a valid contact email.', 422);
}
if ($name === '') {
    json_error('validation', 'Contact name is required.', 422);
}
if (!preg_match('/^\+?[0-9][0-9\s\-()]{6,19}$/', $phone)) {
    json_error('validation', 'Enter a valid phone number.', 422);
}

$data = [
    'user_id' => (int) $user['id'],
    'name' => $name,
    'phone' => $phone,
    'relation' => $relation,
];
// Optional SOS alert email; only stored once the column migration has
// run, so an older DB never breaks contact creation.
if ($email !== ''
    && fetch_one("SHOW COLUMNS FROM emergency_contacts LIKE 'email'") !== null) {
    $data['email'] = $email;
}
$id = insert_row('emergency_contacts', $data);
$row = fetch_one('SELECT * FROM emergency_contacts WHERE id = ?', [$id]);
json_success([
    'id' => (string) $row['id'],
    'name' => $row['name'],
    'phone' => $row['phone'],
    'relation' => $row['relation'],
    'email' => $row['email'] ?? null,
    'created_at' => $row['created_at'],
], 201);
