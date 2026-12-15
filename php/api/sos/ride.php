<?php
/**
 * Active SOS alerts on a ride you are part of (poster or accepted
 * companion), so the other side can open the live map instead of finding
 * out after the fact.
 */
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
    "SELECT id FROM ride_requests
     WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
    [$rideId, (int) $user['id']]
) !== null;
if (!$involved) {
    json_error('forbidden', 'You are not on this ride.', 403);
}

$rows = fetch_all(
    "SELECT s.*, u.name FROM sos_events s JOIN users u ON u.id = s.user_id
     WHERE s.ride_status_id = ? AND s.status <> 'resolved'
     ORDER BY s.created_at DESC",
    [$rideId]
);
json_success(array_map(function (array $e): array {
    $out = sos_out($e);
    $out['user_name'] = $e['name'];
    return $out;
}, $rows));
