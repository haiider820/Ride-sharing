<?php
/** Rider cancels their ride-now search; every bid is withdrawn. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$id = query_id();

$hail = fetch_one('SELECT * FROM hail_requests WHERE id = ?', [$id]);
if ($hail === null) {
    json_error('not_found', 'Request not found.', 404);
}
if ((int) $hail['rider_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your request.', 403);
}
if ($hail['status'] !== 'searching') {
    json_error('validation', 'This request is no longer searching.', 400);
}
$cancelled = q(
    "UPDATE hail_requests SET status = 'cancelled' WHERE id = ? AND status = 'searching'",
    [$id]
);
if ($cancelled->rowCount() !== 1) {
    json_error('validation', 'This request is no longer searching.', 400);
}
q("UPDATE hail_bids SET status = 'withdrawn' WHERE hail_id = ? AND status = 'offered'", [$id]);
publish_event('public', 'hail.changed', ['hail_id' => $id]);
json_success(['message' => 'Request cancelled.']);
