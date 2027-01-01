<?php
/** My live ride-now request (with every driver bid) or null. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
// No expiry UPDATE on this poll path: an expired search is filtered
// out here and flipped by jobs/expire.php.
$hail = fetch_one(
    "SELECT * FROM hail_requests
     WHERE rider_id = ?
       AND (status = 'matched' OR (status = 'searching' AND expires_at > NOW()))
     ORDER BY created_at DESC LIMIT 1",
    [(int) $user['id']]
);
json_success($hail === null ? null : hail_out(with_joined_user($hail, $user), $user));
