<?php
/** Raise an SOS alert; returns a share token for the public trip link. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
rate_limit('sos_create:' . $user['id'], 5, 3600);

$body = request_body();
$rideId = isset($body['ride_status_id']) && $body['ride_status_id'] !== null && $body['ride_status_id'] !== ''
    ? body_id($body, 'ride_status_id')
    : null;
if ($rideId !== null && fetch_one('SELECT id FROM ride_statuses WHERE id = ?', [$rideId]) === null) {
    json_error('not_found', 'Ride not found.', 404);
}
$message = sanitise_free_text((string) ($body['message'] ?? ''), 300);

$id = insert_row('sos_events', [
    'user_id' => (int) $user['id'],
    'ride_status_id' => $rideId,
    'message' => $message,
    'share_token' => bin2hex(random_bytes(16)),
]);
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id]);
json_success(sos_out($event), 201);
