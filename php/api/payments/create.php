<?php
/**
 * Pay the fare for a ride you were accepted on.
 *
 * Money integrity rules (the client declares neither amount nor payee):
 *   - ride_status_id is required; the payer must hold an accepted
 *     ride_request on it (companions, package senders, and hail riders
 *     all land there - hail accept creates exactly that pair), and the
 *     payee is always the ride poster.
 *   - The amount is derived server-side: the accepted request's
 *     offer_fare, else the ride's asked_fare, else estimated_fare.
 *     A client-sent amount is ignored; the response carries the real
 *     amount. No fare on record = no payment (never trust the client).
 *   - The ride must be matched, full or completed. Active (nobody
 *     accepted yet), cancelled and expired rides cannot be paid. A
 *     matched/full ride past its departure time is still payable: that
 *     is the ride that just happened, and completion requires payment
 *     first, so payment cannot wait for 'completed'.
 *   - cash is record-only: the driver keeps the physical cash, NO wallet
 *     credit is minted, and the commission is recorded as due in the
 *     ledger. wallet moves balances atomically (payer -amount, payee
 *     +(amount - commission)). card stays a pending intent (no gateway)
 *     and settles nothing.
 *   - One settled payment per (ride, payer). A pending card intent does
 *     not block a later cash/wallet settlement; a repeated card tap
 *     returns the existing intent. An optional idempotency_key (body
 *     field or Idempotency-Key header) makes retries return the
 *     original payment with HTTP 200 instead of paying twice.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/ledger.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$payer = (int) $user['id'];

$method = (string) ($body['method'] ?? 'cash');
if (!in_array($method, ['cash', 'wallet', 'card'], true)) {
    json_error('validation', 'Invalid payment method.', 422);
}
if (!isset($body['ride_status_id']) || $body['ride_status_id'] === null
    || $body['ride_status_id'] === '') {
    json_error('validation', 'A ride is required to pay a fare.', 422);
}
$rideId = body_id($body, 'ride_status_id');
// Only the companion can pay their fare, from their own app.
if (isset($body['payer_id']) && $body['payer_id'] !== null && $body['payer_id'] !== ''
    && body_id($body, 'payer_id') !== $payer) {
    json_error('forbidden', 'Only the companion can pay their fare, from their own app.', 403);
}
$idempotencyKey = trim((string) ($body['idempotency_key']
    ?? $_SERVER['HTTP_IDEMPOTENCY_KEY'] ?? ''));
if ($idempotencyKey !== ''
    && (strlen($idempotencyKey) > 128
        || preg_match('/^[A-Za-z0-9._:\-]+$/', $idempotencyKey) !== 1)) {
    json_error('validation', 'Invalid idempotency key.', 422);
}
if ($idempotencyKey === '') {
    $idempotencyKey = null;
}

$rule = get_or_create_rule();
$paymentId = null;
$replayed = false;

db()->beginTransaction();
try {
    // Lock the ride row first: every payment for this ride serialises
    // here, which makes the one-settled-payment check below race-safe.
    $ride = fetch_one(
        'SELECT * FROM ride_statuses WHERE id = ? FOR UPDATE',
        [$rideId]
    );
    if ($ride === null) {
        db()->rollBack();
        json_error('not_found', 'Ride not found.', 404);
    }

    // Idempotent retry: return the original payment untouched, whatever
    // state the ride has reached since.
    if ($idempotencyKey !== null) {
        $existing = fetch_one(
            'SELECT * FROM payments WHERE payer_id = ? AND idempotency_key = ?',
            [$payer, $idempotencyKey]
        );
        if ($existing !== null) {
            $paymentId = (int) $existing['id'];
            $replayed = true;
            db()->commit();
            json_success(payment_out($existing), 200);
        }
    }

    $payeeId = (int) $ride['user_id'];
    if (isset($body['payee_id']) && $body['payee_id'] !== null && $body['payee_id'] !== ''
        && body_id($body, 'payee_id') !== $payeeId) {
        db()->rollBack();
        json_error('validation', 'The fare is paid to the ride poster.', 422);
    }
    if (!in_array($ride['status'], ['matched', 'full', 'completed'], true)) {
        db()->rollBack();
        json_error(
            'validation',
            'This ride cannot be paid in its current state.',
            400
        );
    }
    $request = fetch_one(
        "SELECT * FROM ride_requests
         WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'
         ORDER BY id LIMIT 1",
        [$rideId, $payer]
    );
    if ($request === null) {
        db()->rollBack();
        json_error('forbidden', 'You were not on this ride.', 403);
    }

    // Server-derived fare: negotiated offer first, then the poster's
    // asked fare, then the estimate. The client amount is ignored.
    $amount = null;
    foreach ([$request['offer_fare'], $ride['asked_fare'], $ride['estimated_fare']] as $fare) {
        if ($fare !== null && (float) $fare > 0) {
            $amount = round((float) $fare, 2);
            break;
        }
    }
    if ($amount === null || $amount > 1_000_000) {
        db()->rollBack();
        json_error(
            'validation',
            'No fare is set for this ride, so it cannot be paid yet.',
            422
        );
    }
    $commission = round($amount * (float) $rule['commission_percent'] / 100, 2);
    $status = $method === 'card' ? 'pending' : 'paid';

    // One settled payment per (ride, payer). A pending card intent is
    // not settled money: it blocks nothing except a duplicate card tap.
    // A settled row wins over an older pending intent (card tap, then
    // cash settlement): order paid first so it can never be masked.
    $prior = fetch_one(
        "SELECT * FROM payments
         WHERE ride_status_id = ? AND payer_id = ?
           AND status IN ('paid', 'pending')
         ORDER BY (status = 'paid') DESC, id LIMIT 1",
        [$rideId, $payer]
    );
    if ($prior !== null && $prior['status'] === 'paid') {
        db()->rollBack();
        json_error('conflict', 'This ride is already paid. Payment is final.', 409);
    }
    if ($prior !== null && $method === 'card') {
        db()->commit();
        json_success(payment_out($prior), 200);
    }

    $paymentId = insert_row('payments', [
        'ride_status_id' => $rideId,
        'payer_id' => $payer,
        'payee_id' => $payeeId,
        'amount' => $amount,
        'commission' => $commission,
        'method' => $method,
        'status' => $status,
        'reference' => 'PAY-' . strtoupper(bin2hex(random_bytes(4))),
        'idempotency_key' => $idempotencyKey,
    ]);

    if ($method === 'wallet' || $method === 'cash') {
        // Lock both user rows in id order (deadlock-free against the
        // reverse payment), then move money with conditional updates.
        $ids = [$payer, $payeeId];
        sort($ids);
        $balances = [];
        foreach ($ids as $id) {
            $row = fetch_one(
                'SELECT wallet_balance FROM users WHERE id = ? FOR UPDATE',
                [$id]
            );
            $balances[$id] = (float) $row['wallet_balance'];
        }
        if ($method === 'wallet') {
            $debit = q(
                'UPDATE users SET wallet_balance = wallet_balance - ?
                 WHERE id = ? AND wallet_balance >= ?',
                [$amount, $payer, $amount]
            );
            if ($debit->rowCount() !== 1) {
                db()->rollBack();
                json_error('validation', 'Not enough wallet balance.', 400);
            }
            $net = round($amount - $commission, 2);
            q(
                'UPDATE users SET wallet_balance = wallet_balance + ? WHERE id = ?',
                [$net, $payeeId]
            );
            ledger_record(
                db(),
                $payer,
                'wallet_payment_debit',
                -rupees_to_paisa($amount),
                rupees_to_paisa($balances[$payer] - $amount),
                'payment',
                $paymentId,
                $payer
            );
            ledger_record(
                db(),
                $payeeId,
                'wallet_payment_credit',
                rupees_to_paisa($net),
                rupees_to_paisa($balances[$payeeId] + $net),
                'payment',
                $paymentId,
                $payer
            );
        } elseif ($commission > 0) {
            // Cash: no wallet credit (the driver already holds the
            // cash); only the commission liability is recorded as due.
            ledger_record(
                db(),
                $payeeId,
                'commission_due',
                -rupees_to_paisa($commission),
                rupees_to_paisa($balances[$payeeId]),
                'payment',
                $paymentId,
                $payer
            );
        }
    }
    // card: pending intent only - no charge, no ledger row.
    db()->commit();
} catch (PDOException $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    // Two concurrent taps with the same idempotency key on different
    // rides: the unique key picks one winner, the loser replays it.
    if ($idempotencyKey !== null && (string) $e->getCode() === '23000') {
        $existing = fetch_one(
            'SELECT * FROM payments WHERE payer_id = ? AND idempotency_key = ?',
            [$payer, $idempotencyKey]
        );
        if ($existing !== null) {
            json_success(payment_out($existing), 200);
        }
    }
    throw $e;
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$payment = fetch_one('SELECT * FROM payments WHERE id = ?', [$paymentId]);
json_success(payment_out($payment), $replayed ? 200 : 201);
