<?php
/**
 * The requester withdraws their request, with a reason.
 *
 * Accepted requests can be withdrawn too ("leave the ride"): the seat is
 * freed and the ride reopens in the feed. The chat stays for history.
 *
 * Race-safe: ride and request rows are locked (ride first, the same
 * order requests/accept.php uses) and rechecked inside the transaction,
 * and the status flip is a conditional UPDATE whose rowCount is the
 * claim - a double-tap or parallel cancel can no longer free the seat
 * twice or charge the late penalty twice.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/ledger.php';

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

$wasAccepted = false;
$late = false;
$penalty = 0.0;
$payPenalty = false;

db()->beginTransaction();
try {
    $ride = fetch_one(
        'SELECT * FROM ride_statuses WHERE id = ? FOR UPDATE',
        [(int) $request['ride_status_id']]
    );
    $request = fetch_one('SELECT * FROM ride_requests WHERE id = ? FOR UPDATE', [$id]);
    if ($request === null || (int) $request['requester_id'] !== (int) $user['id']
        || !in_array($request['status'], ['pending', 'accepted'], true)) {
        db()->rollBack();
        json_error('validation', 'Only a pending or accepted request can be cancelled.', 400);
    }

    if ($request['status'] === 'pending') {
        $claimed = q(
            "UPDATE ride_requests SET status = 'cancelled', cancel_reason = ?
             WHERE id = ? AND status = 'pending'",
            [$reason !== '' ? $reason : 'Cancelled by requester', $id]
        );
        if ($claimed->rowCount() !== 1) {
            db()->rollBack();
            json_error('validation', 'Only a pending or accepted request can be cancelled.', 400);
        }
        db()->commit();
    } else {
        $wasAccepted = true;
        if ($ride === null || in_array($ride['status'], ['completed', 'cancelled', 'expired'], true)) {
            db()->rollBack();
            json_error('closed', 'This ride is already over.', 400);
        }

        // Last-minute opt-out policy: inside 3 hours of departure, leaving
        // either pays a 20% fee to the driver or marks the profile so other
        // drivers can see the person bailed at the last moment.
        $late = strtotime((string) $ride['departure_time']) - time() < 3 * 3600;
        $fare = (float) ($request['offer_fare'] ?? $ride['asked_fare'] ?? $ride['estimated_fare'] ?? 0);
        $penalty = $late ? round($fare * 0.2, 2) : 0.0;
        $payPenalty = $late && !empty($body['pay_penalty']);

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
        }

        // The claim: exactly one caller flips accepted -> cancelled, and
        // only that caller frees seats / applies the penalty below.
        $claimed = q(
            "UPDATE ride_requests SET status = 'cancelled', cancel_reason = ?
             WHERE id = ? AND status = 'accepted'",
            [
                $late
                    ? ($payPenalty
                        ? 'Left late - cancellation fee paid'
                        : 'Left the ride at the last moment')
                    : ($reason !== '' ? $reason : 'Left the ride'),
                $id,
            ]
        );
        if ($claimed->rowCount() !== 1) {
            db()->rollBack();
            json_error('validation', 'Only a pending or accepted request can be cancelled.', 400);
        }

        if ($late) {
            if ($payPenalty) {
                // Fee moves companion -> driver (it was previously
                // debited and recorded as driver earnings without ever
                // being credited). Both sides ledgered.
                $driver = fetch_one(
                    'SELECT wallet_balance FROM users WHERE id = ? FOR UPDATE',
                    [(int) $ride['user_id']]
                );
                q(
                    'UPDATE users SET wallet_balance = wallet_balance - ? WHERE id = ?',
                    [$penalty, (int) $user['id']]
                );
                q(
                    'UPDATE users SET wallet_balance = wallet_balance + ? WHERE id = ?',
                    [$penalty, (int) $ride['user_id']]
                );
                $penaltyPaymentId = insert_row('payments', [
                    'ride_status_id' => (int) $ride['id'],
                    'payer_id' => (int) $user['id'],
                    'payee_id' => (int) $ride['user_id'],
                    'amount' => $penalty,
                    'commission' => 0,
                    'method' => 'wallet',
                    'status' => 'paid',
                    'reference' => 'LATE-' . strtoupper(bin2hex(random_bytes(4))),
                ]);
                ledger_record(db(), (int) $user['id'], 'late_cancel_fee',
                    -rupees_to_paisa($penalty),
                    rupees_to_paisa((float) $wallet['wallet_balance'] - $penalty),
                    'payment', $penaltyPaymentId, (int) $user['id']);
                ledger_record(db(), (int) $ride['user_id'], 'late_cancel_fee_credit',
                    rupees_to_paisa($penalty),
                    rupees_to_paisa((float) $driver['wallet_balance'] + $penalty),
                    'payment', $penaltyPaymentId, (int) $user['id']);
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
                 WHERE id = ? AND status IN ('active', 'matched', 'full')",
                [$seats, $seats, (int) $ride['id']]
            );
        }
        db()->commit();
    }
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
$out = request_payload($request, $user);
if ($wasAccepted) {
    $out['late_cancel'] = $late;
    $out['late_penalty'] = $penalty;
    $out['late_penalty_paid'] = $payPenalty;
}
json_success($out);
