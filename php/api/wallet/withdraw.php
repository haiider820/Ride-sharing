<?php
/**
 * Ask to withdraw from the wallet. Money never leaves on the user's word
 * alone: this only files a request, and an admin approves or rejects it
 * (admin/withdrawals.php). The balance is debited when it is approved.
 *
 * The requested amount is checked against the balance minus requests that
 * are still pending, so the same rupees cannot be requested twice.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$amount = round((float) ($body['amount'] ?? 0), 2);
if ($amount <= 0 || $amount > 1_000_000) {
    json_error('validation', 'Amount must be positive.', 422);
}

$me = fetch_one('SELECT wallet_balance FROM users WHERE id = ?', [(int) $user['id']]);
$pending = (float) fetch_val(
    "SELECT COALESCE(SUM(amount), 0) FROM withdrawal_requests
     WHERE user_id = ? AND status = 'pending'",
    [(int) $user['id']]
);
$available = round((float) $me['wallet_balance'] - $pending, 2);
if ($available < $amount) {
    json_error(
        'validation',
        'Not enough available balance (pending withdrawal requests count).',
        400
    );
}

$id = insert_row('withdrawal_requests', [
    'user_id' => (int) $user['id'],
    'amount' => $amount,
]);
$request = fetch_one('SELECT * FROM withdrawal_requests WHERE id = ?', [$id]);
json_success(withdrawal_out($request), 201);
