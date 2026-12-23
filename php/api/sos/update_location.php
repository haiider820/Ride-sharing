<?php
/**
 * Update the last known position of your own SOS alert, so the public
 * share link can show live progress without a full tracking service.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();

$id = isset($body['id']) && $body['id'] !== '' ? body_id($body, 'id') : null;
$token = trim((string) ($body['share_token'] ?? ''));
if ($id === null && $token === '') {
    json_error('validation', 'An alert id or share token is required.', 422);
}
$event = $id !== null
    ? fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id])
    : fetch_one('SELECT * FROM sos_events WHERE share_token = ?', [$token]);
if ($event === null) {
    json_error('not_found', 'Alert not found.', 404);
}
if ((int) $event['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your alert.', 403);
}
$lat = (float) ($body['lat'] ?? 999);
$lng = (float) ($body['lng'] ?? 999);
if ($lat < -90 || $lat > 90 || $lng < -180 || $lng > 180) {
    json_error('validation', 'Invalid coordinates.', 422);
}
require_pakistan($lat, $lng);
q('UPDATE sos_events SET last_lat = ?, last_lng = ? WHERE id = ?', [$lat, $lng, (int) $event['id']]);
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [(int) $event['id']]);
json_success(sos_out($event));
