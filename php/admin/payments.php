<?php
/** Payments: browse by method, see commission totals. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';

$admin = require_admin_session();

$method = trim((string) ($_GET['method'] ?? ''));
$allowed = ['', 'cash', 'wallet', 'card'];
if (!in_array($method, $allowed, true)) {
    $method = '';
}
$payments = $method === ''
    ? fetch_all('SELECT * FROM payments ORDER BY created_at DESC LIMIT 300')
    : fetch_all('SELECT * FROM payments WHERE method = ? ORDER BY created_at DESC LIMIT 300', [$method]);
// Withdrawals (negative wallet rows) are not ride volume.
$settled = array_filter(
    $payments,
    fn (array $p): bool => $p['status'] === 'paid' && (float) $p['amount'] > 0
);
$volume = array_sum(array_map(fn (array $p): float => (float) $p['amount'], $settled));
$commission = array_sum(array_map(fn (array $p): float => (float) $p['commission'], $settled));

$page = 'payments';
$title = 'Payments';
require __DIR__ . '/includes/header.php';
?>
<div class="cards">
  <div class="card"><div class="l">Rows shown</div><div class="n"><?= count($payments) ?></div></div>
  <div class="card"><div class="l">Settled volume</div><div class="n">Rs <?= e(number_format($volume, 0)) ?></div></div>
  <div class="card"><div class="l">Commission</div><div class="n">Rs <?= e(number_format($commission, 0)) ?></div></div>
</div>

<div class="filters" style="margin-top:16px">
  <?php foreach ($allowed as $m): ?>
    <a class="btn" href="payments.php<?= $m !== '' ? '?method=' . e($m) : '' ?>"
       style="<?= $m === $method ? 'border-color:#ff8a3d;font-weight:600' : '' ?>">
      <?= e($m === '' ? 'All' : ucfirst($m)) ?>
    </a>
  <?php endforeach; ?>
</div>

<div class="panel">
<table>
<thead>
<tr><th>Ref</th><th>Payer</th><th>Payee</th><th>Amount</th><th>Commission</th><th>Method</th><th>Status</th><th>Date</th></tr>
</thead>
<tbody>
<?php foreach ($payments as $p): ?>
  <tr>
    <td><?= e($p['reference'] ?? $p['id']) ?></td>
    <td><?= e($p['payer_id']) ?></td>
    <td><?= e($p['payee_id'] ?? '-') ?></td>
    <td>Rs <?= e(number_format((float) $p['amount'], 0)) ?></td>
    <td>Rs <?= e(number_format((float) $p['commission'], 0)) ?></td>
    <td><?= e($p['method']) ?></td>
    <td>
      <span class="badge <?= $p['status'] === 'paid' ? 'good' : 'muted' ?>"><?= e($p['status']) ?></span>
    </td>
    <td class="muted"><?= e($p['created_at']) ?></td>
  </tr>
<?php endforeach; ?>
<?php if ($payments === []): ?>
<tr><td colspan="8" class="muted">No payments yet.</td></tr>
<?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
