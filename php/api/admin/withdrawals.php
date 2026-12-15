<?php
/**
 * Admin review of withdrawal requests.
 *   GET  ?status=pending|approved|rejected|all   list requests
 *   POST {id, action: approve|reject, note?}     decide one
 *
 * Approving is the only place a withdrawal leaves the wallet: the balance
 * is locked, checked and debited, and the negative ledger row is written in
 * the same transaction.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

$admin = require_admin();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $status = (string) ($_GET['status'] ?? 'pending');
    $allowed = ['pending', 'approved', 'rejected', 'all'];
    if (!in_array($status, $allowed, true)) {
        $status = 'pending';
    }
    $rows = $status === 'all'
        ? fetch_all('SELECT * FROM withdrawal_requests ORDER BY created_at DESC LIMIT 300')
        : fetch_all(
            'SELECT * FROM withdrawal_requests WHERE status = ? ORDER BY created_at DESC LIMIT 300',
            [$status]
        );
    $out = [];
    foreach ($rows as $row) {
        $owner = fetch_one('SELECT name, email FROM users WHERE id = ?', [(int) $row['user_id']]);
        $out[] = withdrawal_out($row, $owner);
    }
    json_success($out);
}

require_method('POST');
$body = request_body();
$id = body_id($body);
$action = (string) ($body['action'] ?? '');
if (!in_array($action, ['approve', 'reject'], true)) {
    json_error('validation', 'Action must be approve or reject.', 422);
}
$note = sanitise_free_text((string) ($body['note'] ?? ''), 300) ?: null;

db()->beginTransaction();
try {
    $request = fetch_one(
        'SELECT * FROM withdrawal_requests WHERE id = ? FOR UPDATE',
        [$id]
    );
    if ($request === null) {
        db()->rollBack();
        json_error('not_found', 'Withdrawal request not found.', 404);
    }
    if ($request['status'] !== 'pending') {
        db()->rollBack();
        json_error('already_decided', 'This request has already been decided.', 409);
    }
    if ($action === 'approve') {
        $me = fetch_one(
            'SELECT wallet_balance FROM users WHERE id = ? FOR UPDATE',
            [(int) $request['user_id']]
        );
        $amount = (float) $request['amount'];
        if ((float) $me['wallet_balance'] < $amount) {
            db()->rollBack();
            json_error('validation', 'The user no longer has enough wallet balance.', 400);
        }
        q(
            'UPDATE users SET wallet_balance = wallet_balance - ? WHERE id = ?',
            [$amount, (int) $request['user_id']]
        );
        insert_row('payments', [
            'ride_status_id' => null,
            'payer_id' => (int) $request['user_id'],
            'payee_id' => null,
            'amount' => -$amount,
            'commission' => 0,
            'method' => 'wallet',
            'status' => 'paid',
            'reference' => 'WDR-' . strtoupper(bin2hex(random_bytes(4))),
        ]);
    }
    q(
        "UPDATE withdrawal_requests
         SET status = ?, note = ?, admin_id = ?, decided_at = NOW()
         WHERE id = ?",
        [$action === 'approve' ? 'approved' : 'rejected', $note, (int) $admin['id'], $id]
    );
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

$request = fetch_one('SELECT * FROM withdrawal_requests WHERE id = ?', [$id]);
$owner = fetch_one('SELECT name, email FROM users WHERE id = ?', [(int) $request['user_id']]);
json_success(withdrawal_out($request, $owner));
