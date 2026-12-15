<?php
/** Payment records. Admin only. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

require_admin();
$method = trim((string) ($_GET['method'] ?? ''));
$limit = min(500, max(1, (int) ($_GET['limit'] ?? 200)));
$rows = $method !== ''
    ? fetch_all(
        "SELECT * FROM payments WHERE method = ? ORDER BY created_at DESC LIMIT $limit",
        [$method]
    )
    : fetch_all("SELECT * FROM payments ORDER BY created_at DESC LIMIT $limit");
json_success(array_map('payment_out', $rows));
