<?php
/** My live ride-now request (with every driver bid) or null. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
expire_due_hails();
$hail = fetch_one(
    "SELECT * FROM hail_requests
     WHERE rider_id = ? AND status IN ('searching','matched')
     ORDER BY created_at DESC LIMIT 1",
    [(int) $user['id']]
);
json_success($hail === null ? null : hail_out($hail, $user));
