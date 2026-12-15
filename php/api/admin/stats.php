<?php
/** Dashboard counters. Admin only. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

require_admin();
$dayStart = date('Y-m-d 00:00:00');
// Withdrawals are negative wallet ledger rows: exclude them from the
// payments-today volume (they are not ride payments).
$paid = fetch_all("SELECT amount, commission, created_at FROM payments WHERE status = 'paid' AND amount > 0");
$paymentsToday = 0.0;
$revenue = 0.0;
foreach ($paid as $p) {
    $revenue += (float) $p['commission'];
    if ((string) $p['created_at'] >= $dayStart) {
        $paymentsToday += (float) $p['amount'];
    }
}
json_success([
    'users' => (int) fetch_val('SELECT COUNT(*) FROM users'),
    'drivers' => (int) fetch_val('SELECT COUNT(*) FROM users WHERE is_driver_verified = 1'),
    'pending_drivers' => (int) fetch_val("SELECT COUNT(*) FROM users WHERE driver_status = 'pending'"),
    'suspended' => (int) fetch_val('SELECT COUNT(*) FROM users WHERE is_suspended = 1'),
    'active_rides' => (int) fetch_val("SELECT COUNT(*) FROM ride_statuses WHERE status IN ('active', 'matched')"),
    'open_reports' => (int) fetch_val("SELECT COUNT(*) FROM reports WHERE status = 'open'"),
    'open_sos' => (int) fetch_val("SELECT COUNT(*) FROM sos_events WHERE status != 'resolved'"),
    'payments_today' => round($paymentsToday, 2),
    'revenue_total' => round($revenue, 2),
]);
