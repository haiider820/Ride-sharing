<?php
/**
 * Requests you sent.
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
    'SELECT * FROM ride_requests
     WHERE requester_id = ?
       AND (status IN (\'pending\',\'accepted\')
            OR created_at >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))
     ORDER BY created_at DESC LIMIT 200',
    [(int) $user['id']]
);
json_success(request_payloads($rows, $user));
