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
// Commission the driver still owes the platform. Only cash fares owe
// it: wallet fares already credit amount - commission, so counting
// those too would bill the driver twice.
$commissionDue = (float) fetch_val(
    "SELECT COALESCE(SUM(commission), 0) FROM payments
     WHERE payee_id = ? AND status = 'paid' AND amount > 0
       AND method = 'cash'",
    [(int) $user['id']]
);
json_success(wallet_out($user, $payments, $commissionDue));
