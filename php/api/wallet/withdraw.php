<?php
/**
 * Ask to withdraw from the wallet. Money never leaves on the user's word
 * alone: this files a request and an admin approves or rejects it
 * (admin/withdrawals.php).
 *
 * The amount is held at request time: one atomic conditional update
 * moves it from wallet_balance (spendable) to wallet_held, so parallel
 * requests - or a fare payment racing a withdrawal - can never promise
 * the same rupees twice. Approve pays the held money out; reject
 * releases it back to the balance. Both write ledger rows.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/ledger.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$amount = round((float) ($body['amount'] ?? 0), 2);
if ($amount <= 0 || $amount > 1_000_000) {
    json_error('validation', 'Amount must be positive.', 422);
}
$userId = (int) $user['id'];

db()->beginTransaction();
try {
    $me = fetch_one(
        'SELECT wallet_balance FROM users WHERE id = ? FOR UPDATE',
        [$userId]
    );
    $hold = q(
        'UPDATE users
         SET wallet_balance = wallet_balance - ?,
             wallet_held = wallet_held + ?
         WHERE id = ? AND wallet_balance >= ?',
        [$amount, $amount, $userId, $amount]
    );
    if ($hold->rowCount() !== 1) {
        db()->rollBack();
        json_error('validation', 'Not enough available balance.', 400);
    }
    $id = insert_row('withdrawal_requests', [
        'user_id' => $userId,
        'amount' => $amount,
        'hold_applied' => 1,
    ]);
    ledger_record(
        db(),
        $userId,
        'withdrawal_hold',
        -rupees_to_paisa($amount),
        rupees_to_paisa((float) $me['wallet_balance'] - $amount),
        'withdrawal',
        $id,
        $userId
    );
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$request = fetch_one('SELECT * FROM withdrawal_requests WHERE id = ?', [$id]);
json_success(withdrawal_out($request), 201);
