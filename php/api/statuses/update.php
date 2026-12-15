<?php
/** Edit your own status while it is still live. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('PATCH');

$user = require_auth();
$id = query_id();
$status = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
if ($status === null) {
    json_error('not_found', 'Status not found.', 404);
}
if ((int) $status['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the poster can edit this status.', 403);
}
if (effective_status($status) !== 'active' && effective_status($status) !== 'matched') {
    json_error('not_live', 'This status is no longer open.', 400);
}

$data = ride_status_input(request_body());
update_row('ride_statuses', $id, $data);
$status = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
json_success(ride_status_out($status, $user, $user));
