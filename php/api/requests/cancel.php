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

    // Last-minute opt-out policy: inside 3 hours of departure, leaving
    // either pays a 20% fee to the driver or marks the profile so other
    // drivers can see the person bailed at the last moment.
    $late = strtotime((string) $ride['departure_time']) - time() < 3 * 3600;
    $fare = (float) ($request['offer_fare'] ?? $ride['asked_fare'] ?? $ride['estimated_fare'] ?? 0);
    $penalty = $late ? round($fare * 0.2, 2) : 0.0;
    $payPenalty = $late && !empty($body['pay_penalty']);

    db()->beginTransaction();
    try {
        if ($late) {
            if ($payPenalty) {
                $wallet = fetch_one(
                    'SELECT wallet_balance FROM users WHERE id = ? FOR UPDATE',
                    [(int) $user['id']]
                );
                if ((float) $wallet['wallet_balance'] < $penalty) {
                    db()->rollBack();
                    json_error(
                        'validation',
                        'Not enough wallet balance for the late cancellation fee (Rs '
                        . number_format($penalty, 0) . ').',
                        400
                    );
                }
                q(
                    'UPDATE users SET wallet_balance = wallet_balance - ? WHERE id = ?',
                    [$penalty, (int) $user['id']]
                );
                insert_row('payments', [
                    'ride_status_id' => (int) $ride['id'],
                    'payer_id' => (int) $user['id'],
                    'payee_id' => (int) $ride['user_id'],
                    'amount' => $penalty,
                    'commission' => 0,
                    'method' => 'wallet',
                    'status' => 'paid',
                    'reference' => 'LATE-' . strtoupper(bin2hex(random_bytes(4))),
                ]);
            } else {
                q(
                    'UPDATE users SET late_cancels = late_cancels + 1 WHERE id = ?',
                    [(int) $user['id']]
                );
            }
        }
        // Only a companion occupied a seat; a package never did. A booking
        // of several seats frees all of them.
        if ($request['request_type'] === 'companion') {
            $seats = max(1, (int) $request['seats']);
            q(
                "UPDATE ride_statuses
                 SET status = CASE WHEN companions_accepted <= ? THEN 'active' ELSE 'matched' END,
                     companions_accepted = GREATEST(companions_accepted - ?, 0)
                 WHERE id = ?",
                [$seats, $seats, (int) $ride['id']]
            );
        }
        q(
            "UPDATE ride_requests SET status = 'cancelled', cancel_reason = ? WHERE id = ?",
            [
                $late
                    ? ($payPenalty
                        ? 'Left late - cancellation fee paid'
                        : 'Left the ride at the last moment')
                    : ($reason !== '' ? $reason : 'Left the ride'),
                $id,
            ]
        );
        db()->commit();
    } catch (Throwable $e) {
        if (db()->inTransaction()) {
            db()->rollBack();
        }
        throw $e;
    }
    $request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
    $out = request_payload($request, $user);
    $out['late_cancel'] = $late;
    $out['late_penalty'] = $penalty;
    $out['late_penalty_paid'] = $payPenalty;
    json_success($out);
} else {
    q(
        "UPDATE ride_requests SET status = 'cancelled', cancel_reason = ? WHERE id = ?",
        [$reason !== '' ? $reason : 'Cancelled by requester', $id]
    );
}
$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
