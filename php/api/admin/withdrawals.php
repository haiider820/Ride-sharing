<?php
/**
 * Admin review of withdrawal requests.
 *   GET  ?status=pending|approved|rejected|all   list requests
 *   POST {id, action: approve|reject, note?}     decide one
 *
 * Requests filed after the money-ledger migration already hold their
 * amount in users.wallet_held (moved out of the spendable balance at
 * request time): approve pays that held money out, reject releases it
 * back to the balance. Legacy requests (hold_applied = 0, filed before
 * holds existed) keep the old behaviour: approve debits wallet_balance
 * under lock, reject moves nothing. Every decision writes a ledger row;
 * approval also keeps the negative payments row the app history shows.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/ledger.php';
require_once dirname(__DIR__, 2) . '/admin/includes/audit.php';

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
    $ownerId = (int) $request['user_id'];
    $amount = round((float) $request['amount'], 2);
    $held = (int) ($request['hold_applied'] ?? 0) === 1;
    $me = fetch_one(
        'SELECT wallet_balance, wallet_held FROM users WHERE id = ? FOR UPDATE',
        [$ownerId]
    );
    $balance = (float) $me['wallet_balance'];

    if ($action === 'approve') {
        if ($held) {
            // The money already left the spendable balance at request
            // time; paying out only drains the hold.
            $pay = q(
                'UPDATE users SET wallet_held = wallet_held - ?
                 WHERE id = ? AND wallet_held >= ?',
                [$amount, $ownerId, $amount]
            );
            if ($pay->rowCount() !== 1) {
                db()->rollBack();
                json_error(
                    'validation',
                    'Held funds for this request are missing. Check the ledger before paying.',
                    409
                );
            }
            ledger_record(
                db(), $ownerId, 'withdrawal_payout', 0,
                rupees_to_paisa($balance), 'withdrawal', $id, (int) $admin['id']
            );
        } else {
            $pay = q(
                'UPDATE users SET wallet_balance = wallet_balance - ?
                 WHERE id = ? AND wallet_balance >= ?',
                [$amount, $ownerId, $amount]
            );
            if ($pay->rowCount() !== 1) {
                db()->rollBack();
                json_error('validation', 'The user no longer has enough wallet balance.', 400);
            }
            ledger_record(
                db(), $ownerId, 'withdrawal_payout',
                -rupees_to_paisa($amount),
                rupees_to_paisa($balance - $amount),
                'withdrawal', $id, (int) $admin['id']
            );
        }
        insert_row('payments', [
            'ride_status_id' => null,
            'payer_id' => $ownerId,
            'payee_id' => null,
            'amount' => -$amount,
            'commission' => 0,
            'method' => 'wallet',
            'status' => 'paid',
            'reference' => 'WDR-' . strtoupper(bin2hex(random_bytes(4))),
        ]);
    } elseif ($held) {
        // Reject: release the hold back to the spendable balance.
        $release = q(
            'UPDATE users
             SET wallet_held = wallet_held - ?,
                 wallet_balance = wallet_balance + ?
             WHERE id = ? AND wallet_held >= ?',
            [$amount, $amount, $ownerId, $amount]
        );
        if ($release->rowCount() !== 1) {
            db()->rollBack();
            json_error(
                'validation',
                'Held funds for this request are missing. Check the ledger before rejecting.',
                409
            );
        }
        ledger_record(
            db(), $ownerId, 'withdrawal_release',
            rupees_to_paisa($amount),
            rupees_to_paisa($balance + $amount),
            'withdrawal', $id, (int) $admin['id']
        );
    }
    // Legacy reject: nothing was held, nothing moves.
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
admin_audit('withdrawals.' . $action, 'withdrawal', $id, null, (int) $admin['id']);
json_success(withdrawal_out($request, $owner));
