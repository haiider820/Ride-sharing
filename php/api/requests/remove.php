<?php
/**
 * The poster removes an accepted companion (for example when the wrong
 * person was accepted by mistake). The seat is freed and the ride reopens.
 *
 * Race-safe: ride and request rows are locked (ride first, the same
 * order requests/accept.php uses) and rechecked inside the transaction,
 * and the status flip is a conditional UPDATE whose rowCount is the
 * claim - parallel removes can no longer free the seat twice.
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
    $ride = fetch_one(
        'SELECT * FROM ride_statuses WHERE id = ? FOR UPDATE',
        [(int) $request['ride_status_id']]
    );
    $request = fetch_one('SELECT * FROM ride_requests WHERE id = ? FOR UPDATE', [$id]);
    if ($ride === null || (int) $ride['user_id'] !== (int) $user['id']) {
        db()->rollBack();
        json_error('forbidden', 'Only the poster can remove a companion.', 403);
    }
    if ($request === null || $request['status'] !== 'accepted') {
        db()->rollBack();
        json_error('validation', 'Only an accepted companion can be removed.', 400);
    }
    if (in_array($ride['status'], ['completed', 'cancelled', 'expired'], true)) {
        db()->rollBack();
        json_error('closed', 'This ride is already over.', 400);
    }

    // The claim: exactly one caller flips accepted -> cancelled, and
    // only that caller frees the seat below.
    $claimed = q(
        "UPDATE ride_requests
         SET status = 'cancelled', cancel_reason = 'Removed by the driver'
         WHERE id = ? AND status = 'accepted'",
        [$id]
    );
    if ($claimed->rowCount() !== 1) {
        db()->rollBack();
        json_error('validation', 'Only an accepted companion can be removed.', 400);
    }

    // Only a companion occupied a seat; a package never did. A booking of
    // several seats frees all of them.
    if ($request['request_type'] === 'companion') {
        $seats = max(1, (int) $request['seats']);
        q(
            "UPDATE ride_statuses
             SET status = CASE WHEN companions_accepted <= ? THEN 'active' ELSE 'matched' END,
                 companions_accepted = GREATEST(companions_accepted - ?, 0)
             WHERE id = ? AND status IN ('active', 'matched', 'full')",
            [$seats, $seats, (int) $ride['id']]
        );
    }
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
