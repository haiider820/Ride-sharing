<?php
/**
 * The poster removes an accepted companion (for example when the wrong
 * person was accepted by mistake). The seat is freed and the ride reopens.
 */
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
if ($ride === null) {
    json_error('not_found', 'Status not found.', 404);
}
if ((int) $ride['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the poster can remove a companion.', 403);
}
if ($request['status'] !== 'accepted') {
    json_error('validation', 'Only an accepted companion can be removed.', 400);
}
if (in_array($ride['status'], ['completed', 'cancelled', 'expired'], true)) {
    json_error('closed', 'This ride is already over.', 400);
}

db()->beginTransaction();
try {
    q(
        "UPDATE ride_statuses
         SET status = CASE WHEN companions_accepted <= 1 THEN 'active' ELSE 'matched' END,
             companions_accepted = GREATEST(companions_accepted - 1, 0)
         WHERE id = ?",
        [(int) $ride['id']]
    );
    q(
        "UPDATE ride_requests
         SET status = 'cancelled', cancel_reason = 'Removed by the driver'
         WHERE id = ?",
        [$id]
    );
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
