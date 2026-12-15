<?php
/** Wallet balance plus recent activity. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$payments = fetch_all(
    'SELECT * FROM payments WHERE payer_id = ? OR payee_id = ?
     ORDER BY created_at DESC LIMIT 50',
    [(int) $user['id'], (int) $user['id']]
);
json_success(wallet_out($user, $payments));
