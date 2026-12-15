<?php
/** Statuses you posted, newest first. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
expire_due_statuses();
$rows = fetch_all(
    'SELECT * FROM ride_statuses
     WHERE user_id = ?
       AND (status IN (\'active\',\'matched\',\'full\')
            OR departure_time >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))
     ORDER BY created_at DESC LIMIT 100',
    [(int) $user['id']]
);
json_success(array_map(fn (array $r): array => ride_status_out($r, $user, $user), $rows));
