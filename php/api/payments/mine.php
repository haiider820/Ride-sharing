<?php
/** Payments you made or received. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT * FROM payments WHERE payer_id = ? OR payee_id = ?
     ORDER BY created_at DESC LIMIT 100',
    [(int) $user['id'], (int) $user['id']]
);
json_success(array_map('payment_out', $rows));
