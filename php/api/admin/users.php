<?php
/**
 * Admin user management.
 *   GET   ?query=&role=&driver_status=&limit=   list accounts
 *   PATCH {id, role?, is_suspended?, is_driver_verified?, driver_status?,
 *          wallet_balance?, wallet_delta?}       update one account
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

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
$user = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);
if ($user === null) {
    json_error('not_found', 'User not found.', 404);
}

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
if (array_key_exists('wallet_balance', $body) && $body['wallet_balance'] !== null) {
    $data['wallet_balance'] = max(0.0, round((float) $body['wallet_balance'], 2));
}
if (array_key_exists('wallet_delta', $body) && $body['wallet_delta'] !== null) {
    $data['wallet_balance'] = max(
        0.0,
        round((float) $user['wallet_balance'] + (float) $body['wallet_delta'], 2)
    );
}

if ($data !== []) {
    update_row('users', $id, $data);
}
$user = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);
json_success(public_user($user, $admin, true));
