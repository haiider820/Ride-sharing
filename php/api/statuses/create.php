<?php
/** Post a trip status. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
require_complete_profile($user);
if (($blocked = active_participation((int) $user['id'])) !== null) {
    json_error('already_active', $blocked, 409);
}
rate_limit('status_create:' . $user['id'], 3, 86400);

$data = ride_status_input(request_body());
$id = insert_row('ride_statuses', $data + [
    'user_id' => (int) $user['id'],
    'companions_accepted' => 0,
    'status' => 'active',
]);
$status = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
publish_event('public', 'feed.changed', ['ride_status_id' => $id]);

json_success(ride_status_out($status, $user, $user), 201);
