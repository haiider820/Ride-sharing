<?php
/** Update the signed-in user's profile (partial). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('PATCH');

$user = require_auth();
$body = request_body();
$data = [];

if (array_key_exists('name', $body) && $body['name'] !== null) {
    $name = trim((string) $body['name']);
    if (!valid_display_name($name)) {
        json_error('validation', 'Name can only contain letters, spaces and hyphens (2-50 characters).', 422);
    }
    $data['name'] = $name;
}
if (array_key_exists('city', $body)) {
    $city = trim((string) ($body['city'] ?? ''));
    if ($city === '') {
        $data['city'] = null;
    } elseif (!valid_place_name($city)) {
        json_error('validation', 'City can only contain letters, spaces and hyphens.', 422);
    } else {
        $data['city'] = $city;
    }
}
if (array_key_exists('photo_url', $body)) {
    $photo = trim((string) ($body['photo_url'] ?? ''));
    if ($photo === '') {
        $data['photo_url'] = null;
    } elseif (strlen($photo) > 500
        || (!str_starts_with($photo, '/photos/')
            && !in_array(parse_url($photo, PHP_URL_SCHEME), ['http', 'https'], true))) {
        json_error('validation', 'Photo URL must be an uploaded photo or an http(s) link (max 500 characters).', 422);
    } else {
        $data['photo_url'] = $photo;
    }
}
if (array_key_exists('bio', $body)) {
    $data['bio'] = $body['bio'] === null ? null : sanitise_free_text((string) $body['bio'], 300);
}
if (array_key_exists('gender', $body)) {
    $gender = $body['gender'] === null ? null : (string) $body['gender'];
    if ($gender !== null && !in_array($gender, ['male', 'female', 'other'], true)) {
        json_error('validation', 'Invalid gender.', 422);
    }
    $data['gender'] = $gender;
}
if (array_key_exists('gender_preference', $body) && $body['gender_preference'] !== null) {
    $pref = (string) $body['gender_preference'];
    if (!in_array($pref, ['any', 'womenOnly', 'menOnly'], true)) {
        json_error('validation', 'Invalid gender preference.', 422);
    }
    $data['gender_preference'] = $pref;
}

if ($data !== []) {
    update_row('users', (int) $user['id'], $data);
}
$user = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $user['id']]);
json_success(public_user($user, $user));
