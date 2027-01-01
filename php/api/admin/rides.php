<?php
/**
 * Admin ride management.
 *   GET  ?status=active|all|...   list rides
 *   POST {id}                     cancel a ride
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__, 2) . '/admin/includes/audit.php';

$admin = require_admin();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $status = (string) ($_GET['status'] ?? 'active');
    $limit = min(500, max(1, (int) ($_GET['limit'] ?? 100)));
    $rows = $status === 'all'
        ? fetch_all("SELECT * FROM ride_statuses ORDER BY departure_time DESC LIMIT $limit")
        : fetch_all(
            "SELECT * FROM ride_statuses WHERE status = ? ORDER BY departure_time DESC LIMIT $limit",
            [$status]
        );
    $out = [];
    foreach ($rows as $row) {
        $poster = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $row['user_id']]);
        $out[] = ride_status_out($row, $poster, $admin);
    }
    json_success($out);
}

require_method('POST');
$body = request_body();
$id = body_id($body);
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
if ($ride === null) {
    json_error('not_found', 'Ride not found.', 404);
}
if (in_array($ride['status'], ['completed', 'cancelled', 'expired'], true)) {
    json_error('closed', 'This ride is already over - it cannot be cancelled again.', 400);
}
q("UPDATE ride_statuses SET status = 'cancelled' WHERE id = ?", [$id]);
admin_audit('ride.cancel', 'ride', $id, null, (int) $admin['id']);
q('DELETE FROM ride_locations WHERE ride_status_id = ?', [$id]);
q('DELETE FROM ride_location_points WHERE ride_status_id = ?', [$id]);
json_success(['message' => 'Ride cancelled.']);
