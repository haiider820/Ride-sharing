<?php
/**
 * Share your current position on a ride you are part of. The companion's
 * app reads it with tracking/get.php and shows everyone on the OSM map.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$rideId = body_id($body, 'ride_status_id');
$lat = (float) ($body['lat'] ?? 999);
$lng = (float) ($body['lng'] ?? 999);
if ($lat < -90 || $lat > 90 || $lng < -180 || $lng > 180) {
    json_error('validation', 'Invalid coordinates.', 422);
}
require_pakistan($lat, $lng);

$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$rideId]);
if ($ride === null) {
    json_error('not_found', 'Ride not found.', 404);
}
$involved = (int) $ride['user_id'] === (int) $user['id'] || fetch_one(
    "SELECT id FROM ride_requests WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
    [$rideId, (int) $user['id']]
) !== null;
if (!$involved) {
    json_error('forbidden', 'You are not on this ride.', 403);
}
if (in_array($ride['status'], ['cancelled', 'expired', 'completed'], true)) {
    json_error('closed', 'This ride is no longer live.', 400);
}

q(
    'INSERT INTO ride_locations (ride_status_id, user_id, lat, lng) VALUES (?, ?, ?, ?)
     ON DUPLICATE KEY UPDATE lat = VALUES(lat), lng = VALUES(lng)',
    [$rideId, (int) $user['id'], $lat, $lng]
);

// Append a breadcrumb for the live trail. Both the map screen and the
// foreground tracker can post, so ignore duplicate points: a new one is
// stored only after 10 seconds or after moving ~15 metres.
$last = fetch_one(
    'SELECT lat, lng, recorded_at FROM ride_location_points
     WHERE ride_status_id = ? AND user_id = ?
     ORDER BY id DESC LIMIT 1',
    [$rideId, (int) $user['id']]
);
$addPoint = true;
if ($last !== null) {
    $seconds = time() - strtotime((string) $last['recorded_at']);
    $latMove = abs($lat - (float) $last['lat']);
    $lngMove = abs($lng - (float) $last['lng']);
    $metres = 111320 * sqrt(
        ($latMove * $latMove) +
        ($lngMove * $lngMove * cos(deg2rad($lat)) * cos(deg2rad($lat)))
    );
    $addPoint = $seconds >= 10 || $metres >= 15;
}
if ($addPoint) {
    q(
        'INSERT INTO ride_location_points (ride_status_id, user_id, lat, lng)
         VALUES (?, ?, ?, ?)',
        [$rideId, (int) $user['id'], $lat, $lng]
    );
}

$row = fetch_one(
    'SELECT * FROM ride_locations WHERE ride_status_id = ? AND user_id = ?',
    [$rideId, (int) $user['id']]
);
json_success([
    'ride_status_id' => (string) $rideId,
    'user_id' => (string) $user['id'],
    'lat' => (float) $row['lat'],
    'lng' => (float) $row['lng'],
    'updated_at' => $row['updated_at'],
]);
