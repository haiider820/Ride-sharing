<?php
/**
 * Share your current position on a ride you are part of. The companion's
 * app reads it with tracking/get.php and shows everyone on the OSM map.
 *
 * Cheap on purpose (posted every ~15s per participant): ride+involvement
 * in one query, the live-position upsert always runs, and a breadcrumb
 * is appended only after 10 seconds or ~15 metres of movement, so
 * duplicate pushes from the map screen + foreground tracker (or a
 * stationary phone) cost no trail growth. No re-read after the upsert.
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

$ride = fetch_one(
    "SELECT s.*,
        EXISTS (SELECT 1 FROM ride_requests r
                WHERE r.ride_status_id = s.id AND r.requester_id = ?
                  AND r.status = 'accepted') AS is_companion
     FROM ride_statuses s WHERE s.id = ?",
    [(int) $user['id'], $rideId]
);
if ($ride === null) {
    json_error('not_found', 'Ride not found.', 404);
}
if ((int) $ride['user_id'] !== (int) $user['id'] && !(int) $ride['is_companion']) {
    json_error('forbidden', 'You are not on this ride.', 403);
}
if (in_array($ride['status'], ['cancelled', 'expired', 'completed'], true)) {
    json_error('closed', 'This ride is no longer live.', 400);
}

// The live position always moves, even when no breadcrumb is stored.
q(
    'INSERT INTO ride_locations (ride_status_id, user_id, lat, lng) VALUES (?, ?, ?, ?)
     ON DUPLICATE KEY UPDATE lat = VALUES(lat), lng = VALUES(lng)',
    [$rideId, (int) $user['id'], $lat, $lng]
);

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

json_success([
    'ride_status_id' => (string) $rideId,
    'user_id' => (string) $user['id'],
    'lat' => $lat,
    'lng' => $lng,
    'updated_at' => date('Y-m-d H:i:s'),
]);
