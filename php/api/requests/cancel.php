<?php
/**
 * The requester withdraws their request, with a reason.
 *
 * Accepted requests can be withdrawn too ("leave the ride"): the seat is
 * freed and the ride reopens in the feed. The chat stays for history.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$id = query_id();
$body = request_body();

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
if ($request === null) {
    json_error('not_found', 'Request not found.', 404);
}
if ((int) $request['requester_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the requester can cancel this.', 403);
}
if (!in_array($request['status'], ['pending', 'accepted'], true)) {
    json_error('validation', 'Only a pending or accepted request can be cancelled.', 400);
}

$reason = sanitise_free_text((string) ($body['reason'] ?? ''), 120);

if ($request['status'] === 'accepted') {
    $ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [(int) $request['ride_status_id']]);
    if ($ride === null || in_array($ride['status'], ['completed', 'cancelled', 'expired'], true)) {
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
            "UPDATE ride_requests SET status = 'cancelled', cancel_reason = ? WHERE id = ?",
            [$reason !== '' ? $reason : 'Left the ride', $id]
        );
        db()->commit();
    } catch (Throwable $e) {
        if (db()->inTransaction()) {
            db()->rollBack();
        }
        throw $e;
    }
} else {
    q(
        "UPDATE ride_requests SET status = 'cancelled', cancel_reason = ? WHERE id = ?",
        [$reason !== '' ? $reason : 'Cancelled by requester', $id]
    );
}
$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
