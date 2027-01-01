<?php
/**
 * Everyone's last known position on a ride you are part of.
 *
 * Trail payload is bounded (it is polled every few seconds):
 *   no params   -> the latest 300 breadcrumb points overall, ascending
 *                  per participant (older trail simply falls off)
 *   since_id=N  -> points after N, ascending (delta poll; each point
 *                  carries its id so the client can advance the cursor)
 *   limit=1..1000 (default 300)
 * X-Has-More / X-Last-Point-Id headers carry the page state.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rideId = query_id('ride_status_id');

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

$rows = fetch_all(
    'SELECT l.user_id, l.lat, l.lng, l.updated_at, u.name
     FROM ride_locations l JOIN users u ON u.id = l.user_id
     WHERE l.ride_status_id = ?
     ORDER BY l.updated_at DESC',
    [$rideId]
);

$limit = max(1, min(1000, (int) ($_GET['limit'] ?? 300)));
$sinceId = isset($_GET['since_id']) ? max(0, (int) $_GET['since_id']) : null;
if ($sinceId !== null) {
    $points = fetch_all(
        'SELECT id, user_id, lat, lng, recorded_at
         FROM ride_location_points
         WHERE ride_status_id = ? AND id > ?
           AND recorded_at >= DATE_SUB(NOW(), INTERVAL 2 HOUR)
         ORDER BY id ASC LIMIT ' . ($limit + 1),
        [$rideId, $sinceId]
    );
    $hasMore = count($points) > $limit;
    $points = array_slice($points, 0, $limit);
} else {
    $points = fetch_all(
        'SELECT id, user_id, lat, lng, recorded_at
         FROM ride_location_points
         WHERE ride_status_id = ?
           AND recorded_at >= DATE_SUB(NOW(), INTERVAL 2 HOUR)
         ORDER BY id DESC LIMIT ' . ($limit + 1),
        [$rideId]
    );
    $hasMore = count($points) > $limit;
    $points = array_reverse(array_slice($points, 0, $limit));
}
header('X-Has-More: ' . ($hasMore ? '1' : '0'));
if ($points !== []) {
    header('X-Last-Point-Id: ' . (int) $points[count($points) - 1]['id']);
}

$trails = [];
foreach ($points as $point) {
    $trails[(string) $point['user_id']][] = [
        'id' => (string) $point['id'],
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
