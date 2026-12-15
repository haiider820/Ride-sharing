<?php
/** One request: readable only by the poster and the requester. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$id = query_id();

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
if ($request === null) {
    json_error('not_found', 'Request not found.', 404);
}
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [(int) $request['ride_status_id']]);
$isPoster = $ride !== null && (int) $ride['user_id'] === (int) $user['id'];
$isRequester = (int) $request['requester_id'] === (int) $user['id'];
if (!$isPoster && !$isRequester) {
    json_error('forbidden', 'Not your request.', 403);
}
json_success(request_payload($request, $user));
