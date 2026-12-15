<?php
/** Everyone's last known position on a ride you are part of. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rideId = query_id('ride_status_id');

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

$rows = fetch_all(
    'SELECT l.user_id, l.lat, l.lng, l.updated_at, u.name
     FROM ride_locations l JOIN users u ON u.id = l.user_id
     WHERE l.ride_status_id = ?
     ORDER BY l.updated_at DESC',
    [$rideId]
);

// Only the last two hours of breadcrumbs are useful (and small enough to
// poll every five seconds). Old rows are pruned by the expiry job.
$points = fetch_all(
    'SELECT user_id, lat, lng, recorded_at
     FROM ride_location_points
     WHERE ride_status_id = ? AND recorded_at >= DATE_SUB(NOW(), INTERVAL 2 HOUR)
     ORDER BY id ASC',
    [$rideId]
);
$trails = [];
foreach ($points as $point) {
    $trails[(string) $point['user_id']][] = [
        'lat' => (float) $point['lat'],
        'lng' => (float) $point['lng'],
        'at' => $point['recorded_at'],
    ];
}

json_success(array_map(fn (array $r): array => [
    'user_id' => (string) $r['user_id'],
    'name' => $r['name'],
    'lat' => (float) $r['lat'],
    'lng' => (float) $r['lng'],
    'updated_at' => $r['updated_at'],
    'trail' => $trails[(string) $r['user_id']] ?? [],
], $rows));
