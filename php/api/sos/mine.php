<?php
/** Your SOS alerts. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT * FROM sos_events WHERE user_id = ? ORDER BY created_at DESC LIMIT 50',
    [(int) $user['id']]
);
json_success(array_map('sos_out', $rows));
