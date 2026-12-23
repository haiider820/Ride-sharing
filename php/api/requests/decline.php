<?php
/** Poster declines a pending request. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$id = query_id();

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
if ($request === null) {
    json_error('not_found', 'Request not found.', 404);
}
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [(int) $request['ride_status_id']]);
if ($ride === null || (int) $ride['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the poster can answer a request.', 403);
}
if ($request['status'] !== 'pending') {
    json_error('already_answered', 'This request has already been answered.', 400);
}
q("UPDATE ride_requests SET status = 'declined' WHERE id = ?", [$id]);
publish_event(
    'ride:' . (int) $ride['id'],
    'request.declined',
    ['request_id' => $id, 'ride_status_id' => (int) $ride['id']],
    [(int) $request['requester_id'], (int) $ride['user_id']]
);
$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
