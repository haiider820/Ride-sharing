<?php
/** Admin overview: the same counters the API's /admin/stats returns. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';

$admin = require_admin_session();

$dayStart = date('Y-m-d 00:00:00');
// Withdrawals are negative wallet ledger rows: not ride payments.
$paid = fetch_all("SELECT amount, commission, created_at FROM payments WHERE status = 'paid' AND amount > 0");
$paymentsToday = 0.0;
$revenue = 0.0;
foreach ($paid as $p) {
    $revenue += (float) $p['commission'];
    if ((string) $p['created_at'] >= $dayStart) {
        $paymentsToday += (float) $p['amount'];
    }
}
$stats = [
    'Users' => (int) fetch_val('SELECT COUNT(*) FROM users'),
    'Drivers' => (int) fetch_val('SELECT COUNT(*) FROM users WHERE is_driver_verified = 1'),
    'Pending drivers' => (int) fetch_val("SELECT COUNT(*) FROM users WHERE driver_status = 'pending'"),
    'Suspended' => (int) fetch_val('SELECT COUNT(*) FROM users WHERE is_suspended = 1'),
    'Active rides' => (int) fetch_val("SELECT COUNT(*) FROM ride_statuses WHERE status IN ('active', 'matched')"),
    'Open reports' => (int) fetch_val("SELECT COUNT(*) FROM reports WHERE status = 'open'"),
    'Open SOS' => (int) fetch_val("SELECT COUNT(*) FROM sos_events WHERE status != 'resolved'"),
    'Payments today' => 'Rs ' . number_format($paymentsToday, 0),
    'Commission total' => 'Rs ' . number_format($revenue, 0),
];

$page = 'index';
$title = 'Overview';
require __DIR__ . '/includes/header.php';
?>
<div class="cards">
  <?php foreach ($stats as $label => $value): ?>
    <div class="card">
      <div class="l"><?= e($label) ?></div>
      <div class="n"><?= e($value) ?></div>
    </div>
  <?php endforeach; ?>
</div>

<div class="panel">
  <h2 style="margin-top:0">From here you can</h2>
  <p class="muted">
    manage accounts and wallets, approve or reject driver applications, cancel rides,
    resolve reports and SOS alerts, edit the fare rules and inspect payments.
  </p>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
