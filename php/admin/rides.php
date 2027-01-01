<?php
/** Ride statuses: browse by status and cancel when needed. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';

$admin = require_admin_session();

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $id = (int) ($_POST['id'] ?? 0);
    $ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
    if ($ride !== null) {
        q("UPDATE ride_statuses SET status = 'cancelled' WHERE id = ?", [$id]);
        admin_audit('ride.cancel', 'ride', $id);
    }
    header('Location: rides.php?status=' . urlencode((string) ($_GET['status'] ?? 'active')) . '&msg=cancelled');
    exit;
}

$status = (string) ($_GET['status'] ?? 'active');
$allowed = ['active', 'matched', 'full', 'completed', 'expired', 'cancelled', 'all'];
if (!in_array($status, $allowed, true)) {
    $status = 'active';
}
$rides = $status === 'all'
    ? fetch_all('SELECT * FROM ride_statuses ORDER BY departure_time DESC LIMIT 200')
    : fetch_all(
        'SELECT * FROM ride_statuses WHERE status = ? ORDER BY departure_time DESC LIMIT 200',
        [$status]
    );

$page = 'rides';
$title = 'Rides';
require __DIR__ . '/includes/header.php';
?>
<?php if (($_GET['msg'] ?? '') === 'cancelled'): ?><div class="ok">Ride cancelled.</div><?php endif; ?>
<div class="filters">
  <?php foreach ($allowed as $s): ?>
    <a class="btn <?= $s === $status ? 'on' : '' ?>" href="rides.php?status=<?= e($s) ?>"><?= e(ucfirst($s)) ?></a>
  <?php endforeach; ?>
</div>

<div class="panel">
<table>
<thead>
<tr><th>ID</th><th>Route</th><th>Poster</th><th>Spots</th><th>Departure</th><th>Status</th><th></th></tr>
</thead>
<tbody>
<?php foreach ($rides as $r): ?>
  <?php $poster = fetch_one('SELECT name, email FROM users WHERE id = ?', [(int) $r['user_id']]); ?>
  <tr>
    <td><?= e($r['id']) ?></td>
    <td><?= e($r['origin_text']) ?> → <?= e($r['destination_text']) ?></td>
    <td><?= e($poster['name'] ?? 'unknown') ?><br><span class="muted"><?= e($poster['email'] ?? '') ?></span></td>
    <td><?= (int) $r['companions_accepted'] ?>/<?= (int) $r['companion_limit'] ?></td>
    <td class="muted"><?= e($r['departure_time']) ?></td>
    <td><span class="badge <?= $r['status'] === 'active' ? 'good' : 'muted' ?>"><?= e($r['status']) ?></span></td>
    <td>
      <?php if (!in_array($r['status'], ['cancelled', 'expired'], true)): ?>
        <form method="post" action="rides.php?status=<?= e($status) ?>">
          <?= csrf_field() ?>
          <input type="hidden" name="id" value="<?= (int) $r['id'] ?>">
          <button class="danger">Cancel ride</button>
        </form>
      <?php endif; ?>
    </td>
  </tr>
<?php endforeach; ?>
<?php if ($rides === []): ?>
<tr><td colspan="7" class="muted">No rides with status "<?= e($status) ?>".</td></tr>
<?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
