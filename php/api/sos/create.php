<?php
/** Raise an SOS alert; returns a share token for the public trip link. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/notify.php';

require_method('POST');

$user = require_auth();
rate_limit('sos_create:' . $user['id'], 5, 3600);

$body = request_body();
$rideId = isset($body['ride_status_id']) && $body['ride_status_id'] !== null && $body['ride_status_id'] !== ''
    ? body_id($body, 'ride_status_id')
    : null;
$coRiderIds = [];
if ($rideId !== null) {
    $ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$rideId]);
    if ($ride === null) {
        json_error('not_found', 'Ride not found.', 404);
    }
    // Involvement check: only the poster, an accepted companion, or a
    // hail participant of this ride may attach an SOS to it. Anyone may
    // still raise an SOS with no ride id.
    $participants = sos_co_rider_ids($rideId, 0);
    $coRiderIds = array_values(array_diff($participants, [(int) $user['id']]));
    $involved = in_array((int) $user['id'], $participants, true);
    if (!$involved) {
        json_error('forbidden', 'You are not on this ride.', 403);
    }
}
$message = sanitise_free_text((string) ($body['message'] ?? ''), 300);

// Optional starting position (additive; the app may send it later).
$lat = isset($body['lat']) && is_numeric($body['lat']) ? (float) $body['lat'] : null;
$lng = isset($body['lng']) && is_numeric($body['lng']) ? (float) $body['lng'] : null;
if ($lat !== null && $lng !== null) {
    require_pakistan($lat, $lng);
} else {
    $lat = $lng = null;
}

$row = [
    'user_id' => (int) $user['id'],
    'ride_status_id' => $rideId,
    'message' => $message,
    'share_token' => bin2hex(random_bytes(16)),
    'last_lat' => $lat,
    'last_lng' => $lng,
];
try {
    // Share links live 24 hours, not forever.
    $id = insert_row('sos_events', $row + [
        'share_expires_at' => date('Y-m-d H:i:s', time() + 86400),
    ]);
} catch (Throwable) {
    // Pre-migration database has no share_expires_at column yet;
    // share.php still enforces created_at + 24h there.
    $id = insert_row('sos_events', $row);
}
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id]);

// Alert co-riders + admins (realtime) and emergency contacts (email).
// Best-effort by design: notify_sos never throws.
notify_sos($event, $user, $coRiderIds);

$out = sos_out($event);
$out['share_expires_at'] = $event['share_expires_at']
    ?? date('Y-m-d H:i:s', strtotime((string) $event['created_at']) + 86400);
json_success($out, 201);
