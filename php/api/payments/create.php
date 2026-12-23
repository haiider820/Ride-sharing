<?php
/**
 * Pay a fare. Cash settles directly, wallet moves balances (payer loses
 * the amount, payee gains amount - commission), and card is recorded as a
 * pending intent because no card gateway is connected.
 *
 * Only the person paying can declare the amount - a driver-written amount
 * would let them under-report and shrink the platform commission.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();

$amount = round((float) ($body['amount'] ?? 0), 2);
$method = (string) ($body['method'] ?? 'cash');
if ($amount <= 0 || $amount > 1_000_000) {
    json_error('validation', 'Amount must be positive.', 422);
}
if (!in_array($method, ['cash', 'wallet', 'card'], true)) {
    json_error('validation', 'Invalid payment method.', 422);
}

$rideId = isset($body['ride_status_id']) && $body['ride_status_id'] !== null && $body['ride_status_id'] !== ''
    ? body_id($body, 'ride_status_id')
    : null;
$payeeId = isset($body['payee_id']) && $body['payee_id'] !== null && $body['payee_id'] !== ''
    ? body_id($body, 'payee_id')
    : null;
// Only the companion can declare what they paid: a driver-written amount
// would let them under-report and shrink the platform commission.
if (isset($body['payer_id']) && $body['payer_id'] !== null && $body['payer_id'] !== ''
    && body_id($body, 'payer_id') !== (int) $user['id']) {
    json_error('forbidden', 'Only the companion can pay their fare, from their own app.', 403);
}

$ride = null;
if ($rideId !== null) {
    $ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$rideId]);
    if ($ride === null) {
        json_error('not_found', 'Ride not found.', 404);
    }
    $involved = (int) $ride['user_id'] === (int) $user['id'] || fetch_one(
        "SELECT id FROM ride_requests
         WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
        [$rideId, (int) $user['id']]
    ) !== null;
    if (!$involved) {
        json_error('forbidden', 'You were not on this ride.', 403);
    }
    if ($payeeId === null && (int) $ride['user_id'] !== (int) $user['id']) {
        $payeeId = (int) $ride['user_id'];
    }
}
if ($payeeId !== null && fetch_one('SELECT id FROM users WHERE id = ?', [$payeeId]) === null) {
    json_error('not_found', 'Payee not found.', 404);
}

$payer = (int) $user['id'];
$rule = get_or_create_rule();
$commission = round($amount * (float) $rule['commission_percent'] / 100, 2);
$status = 'paid';

db()->beginTransaction();
try {
    // A ride is paid once per payer/payee pair: lock the ride row and
    // refuse a second paid or pending payment (the app also hides the
    // button, but the server is the source of truth).
    if ($rideId !== null) {
        fetch_one('SELECT id FROM ride_statuses WHERE id = ? FOR UPDATE', [$rideId]);
        $existing = fetch_one(
            "SELECT id FROM payments
             WHERE ride_status_id = ? AND payer_id = ? AND payee_id <=> ?
               AND status IN ('paid', 'pending')
             LIMIT 1",
            [$rideId, $payer, $payeeId]
        );
        if ($existing !== null) {
            db()->rollBack();
            json_error('conflict', 'This ride is already paid. Payment is final.', 409);
        }
    }
    // Money the driver actually received lands in their wallet - for cash
    // as well as wallet payments - and the commission is tracked separately
    // (wallet balance shows what is due to the platform).
    if ($method === 'wallet') {
        $me = fetch_one('SELECT wallet_balance FROM users WHERE id = ?', [$payer]);
        if ((float) $me['wallet_balance'] < $amount) {
            db()->rollBack();
            json_error('validation', 'Not enough wallet balance.', 400);
        }
        q('UPDATE users SET wallet_balance = wallet_balance - ? WHERE id = ?', [$amount, $payer]);
        if ($payeeId !== null) {
            q(
                'UPDATE users SET wallet_balance = wallet_balance + ? WHERE id = ?',
                [$amount, $payeeId]
            );
        }
    } elseif ($method === 'cash') {
        if ($payeeId !== null) {
            q(
                'UPDATE users SET wallet_balance = wallet_balance + ? WHERE id = ?',
                [$amount, $payeeId]
            );
        }
    } elseif ($method === 'card') {
        // Intent only: no gateway is connected, so nothing is charged.
        $status = 'pending';
    }

    $id = insert_row('payments', [
        'ride_status_id' => $rideId,
        'payer_id' => $payer,
        'payee_id' => $payeeId,
        'amount' => $amount,
        'commission' => $commission,
        'method' => $method,
        'status' => $status,
        'reference' => 'PAY-' . strtoupper(bin2hex(random_bytes(4))),
    ]);
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$payment = fetch_one('SELECT * FROM payments WHERE id = ?', [$id]);
json_success(payment_out($payment), 201);
