<?php
/**
 * Requests waiting on your posted statuses.
 *
 * No expiry UPDATE on this read path (jobs/expire.php sweeps; a pending
 * request past its timer already serialises as expired), and the page's
 * requesters/rides batch-load in two IN (...) queries.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT r.* FROM ride_requests r
     JOIN ride_statuses s ON s.id = r.ride_status_id
     WHERE s.user_id = ?
       AND (r.status IN (\'pending\',\'accepted\')
            OR r.created_at >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))
     ORDER BY r.created_at DESC LIMIT 200',
    [(int) $user['id']]
);
json_success(request_payloads($rows, $user));
