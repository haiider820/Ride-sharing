<?php
/** One status by id. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$id = query_id();
$status = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
if ($status === null) {
    json_error('not_found', 'Status not found.', 404);
}
$poster = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $status['user_id']]);
json_success(ride_status_out($status, $poster, $user));
