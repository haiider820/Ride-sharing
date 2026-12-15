<?php
/** Cancel your own status. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('DELETE');

$user = require_auth();
$id = query_id();
$status = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
if ($status === null) {
    json_error('not_found', 'Status not found.', 404);
}
if ((int) $status['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the poster can cancel this status.', 403);
}
if (in_array($status['status'], ['completed', 'cancelled', 'expired'], true)) {
    json_error('closed', 'This ride is already over - it cannot be cancelled again.', 400);
}
q("UPDATE ride_statuses SET status = 'cancelled' WHERE id = ?", [$id]);
q('DELETE FROM ride_locations WHERE ride_status_id = ?', [$id]);
q('DELETE FROM ride_location_points WHERE ride_status_id = ?', [$id]);
json_success(['message' => 'Status cancelled.']);
