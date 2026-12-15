<?php
/** Register a device token for a future push provider. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$token = trim((string) ($body['token'] ?? ''));
$platform = (string) ($body['platform'] ?? 'android');
if ($token === '' || strlen($token) > 255) {
    json_error('validation', 'A device token is required.', 422);
}
if (!in_array($platform, ['android', 'ios', 'web'], true)) {
    json_error('validation', 'Invalid platform.', 422);
}
$existing = fetch_one('SELECT id FROM device_tokens WHERE token = ?', [$token]);
if ($existing !== null) {
    update_row('device_tokens', (int) $existing['id'], [
        'user_id' => (int) $user['id'],
        'platform' => $platform,
    ]);
} else {
    insert_row('device_tokens', [
        'user_id' => (int) $user['id'],
        'token' => $token,
        'platform' => $platform,
    ]);
}
json_success(['message' => 'Device registered.'], 201);
