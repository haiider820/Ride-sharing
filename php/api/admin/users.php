<?php
/**
 * Admin user management.
 *   GET   ?query=&role=&driver_status=&limit=   list accounts
 *   PATCH {id, role?, is_suspended?, is_driver_verified?, driver_status?,
 *          wallet_balance?, wallet_delta?}       update one account
 *
 * Wallet edits are audited: the user row is locked, the new balance is
 * computed from the locked value (never a stale read), and an
 * admin_adjustment ledger row records the delta and the acting admin.
 * wallet_held is not touched - held withdrawal money stays held.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/ledger.php';
require_once dirname(__DIR__, 2) . '/admin/includes/audit.php';

$admin = require_admin();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $where = ['1 = 1'];
    $params = [];
    $query = trim((string) ($_GET['query'] ?? ''));
    if ($query !== '') {
        $where[] = '(name LIKE ? OR email LIKE ?)';
        $params[] = '%' . $query . '%';
        $params[] = '%' . $query . '%';
    }
    $role = trim((string) ($_GET['role'] ?? ''));
    if ($role !== '') {
        $where[] = 'role = ?';
        $params[] = $role;
    }
    $driver = trim((string) ($_GET['driver_status'] ?? ''));
    if ($driver !== '') {
        $where[] = 'driver_status = ?';
        $params[] = $driver;
    }
    $limit = min(500, max(1, (int) ($_GET['limit'] ?? 100)));
    $rows = fetch_all(
        'SELECT * FROM users WHERE ' . implode(' AND ', $where)
        . " ORDER BY created_at DESC LIMIT $limit",
        $params
    );
    json_success(array_map(fn (array $u): array => public_user($u, $admin, true), $rows));
}

require_method('PATCH');
$body = request_body();
$id = body_id($body);

$data = [];
if (array_key_exists('role', $body) && $body['role'] !== null) {
    if (!in_array($body['role'], ['user', 'admin'], true)) {
        json_error('validation', 'Invalid role.', 422);
    }
    $data['role'] = $body['role'];
}
if (array_key_exists('is_suspended', $body) && $body['is_suspended'] !== null) {
    $data['is_suspended'] = $body['is_suspended'] ? 1 : 0;
}
if (array_key_exists('is_driver_verified', $body) && $body['is_driver_verified'] !== null) {
    $data['is_driver_verified'] = $body['is_driver_verified'] ? 1 : 0;
}
if (array_key_exists('driver_status', $body) && $body['driver_status'] !== null) {
    $status = (string) $body['driver_status'];
    if (!in_array($status, ['none', 'pending', 'approved', 'rejected'], true)) {
        json_error('validation', 'Invalid driver status.', 422);
    }
    $data['driver_status'] = $status;
    if ($status === 'approved') {
        $data['is_driver_verified'] = 1;
    } elseif (in_array($status, ['none', 'rejected'], true)) {
        $data['is_driver_verified'] = 0;
    }
}
$setBalance = array_key_exists('wallet_balance', $body) && $body['wallet_balance'] !== null
    ? max(0.0, round((float) $body['wallet_balance'], 2))
    : null;
$deltaBalance = array_key_exists('wallet_delta', $body) && $body['wallet_delta'] !== null
    ? (float) $body['wallet_delta']
    : null;

db()->beginTransaction();
try {
    $user = fetch_one('SELECT * FROM users WHERE id = ? FOR UPDATE', [$id]);
    if ($user === null) {
        db()->rollBack();
        json_error('not_found', 'User not found.', 404);
    }
    // wallet_delta wins over wallet_balance when both are sent (the
    // previous behaviour), computed from the locked current balance.
    $newBalance = null;
    if ($deltaBalance !== null) {
        $newBalance = max(0.0, round((float) $user['wallet_balance'] + $deltaBalance, 2));
    } elseif ($setBalance !== null) {
        $newBalance = $setBalance;
    }
    if ($newBalance !== null) {
        $data['wallet_balance'] = $newBalance;
    }
    if ($data !== []) {
        update_row('users', $id, $data);
    }
    if ($newBalance !== null) {
        $deltaPaisa = rupees_to_paisa($newBalance)
            - rupees_to_paisa((float) $user['wallet_balance']);
        if ($deltaPaisa !== 0) {
            ledger_record(
                db(), $id, 'admin_adjustment', $deltaPaisa,
                rupees_to_paisa($newBalance), 'user', $id, (int) $admin['id']
            );
        }
    }
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

admin_audit('users.update', 'user', $id, json_encode(array_keys($data)), (int) $admin['id']);
$user = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);
json_success(public_user($user, $admin, true));
