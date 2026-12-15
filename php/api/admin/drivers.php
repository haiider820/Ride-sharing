<?php
/** Driver applications by status (or all applications). Admin only. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$admin = require_admin();
$status = (string) ($_GET['status'] ?? 'pending');
if (!in_array($status, ['pending', 'approved', 'rejected', 'all'], true)) {
    $status = 'pending';
}
$rows = $status === 'all'
    ? fetch_all(
        "SELECT * FROM users WHERE driver_status <> 'none'
         ORDER BY created_at DESC LIMIT 200"
    )
    : fetch_all(
        'SELECT * FROM users WHERE driver_status = ? ORDER BY created_at DESC LIMIT 200',
        [$status]
    );
json_success(array_map(fn (array $u): array => public_user($u, $admin, true), $rows));
