<?php
/** Requests waiting on your posted statuses. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
expire_due_requests();
$rows = fetch_all(
    'SELECT r.* FROM ride_requests r
     JOIN ride_statuses s ON s.id = r.ride_status_id
     WHERE s.user_id = ?
       AND (r.status IN (\'pending\',\'accepted\')
            OR r.created_at >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))
     ORDER BY r.created_at DESC LIMIT 200',
    [(int) $user['id']]
);
json_success(array_map(fn (array $r): array => request_payload($r, $user), $rows));
