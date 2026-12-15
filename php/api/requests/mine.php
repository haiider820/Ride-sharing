<?php
/** Requests you sent. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
expire_due_requests();
$rows = fetch_all(
    'SELECT * FROM ride_requests
     WHERE requester_id = ?
       AND (status IN (\'pending\',\'accepted\')
            OR created_at >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))
     ORDER BY created_at DESC LIMIT 200',
    [(int) $user['id']]
);
json_success(array_map(fn (array $r): array => request_payload($r, $user), $rows));
