<?php
/** SOS alerts: see the last known position on OSM and resolve. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';

$admin = require_admin_session();

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $id = (int) ($_POST['id'] ?? 0);
    if ($id > 0) {
        q("UPDATE sos_events SET status = 'resolved' WHERE id = ?", [$id]);
        try {
            q('UPDATE sos_events SET share_expires_at = NOW() WHERE id = ?', [$id]);
        } catch (Throwable) {
            // Pre-migration column; share.php rejects resolved anyway.
        }
        admin_audit('sos.resolve', 'sos', $id);
    }
    header('Location: sos.php');
    exit;
}

$events = fetch_all('SELECT * FROM sos_events ORDER BY created_at DESC LIMIT 200');

$page = 'sos';
$title = 'SOS alerts';
require __DIR__ . '/includes/header.php';
?>
<div class="panel">
<table>
<thead>
<tr><th>ID</th><th>User</th><th>Message</th><th>Last position</th><th>Status</th><th>Raised</th><th></th></tr>
</thead>
<tbody>
<?php foreach ($events as $ev): ?>
  <?php $owner = fetch_one('SELECT name, email FROM users WHERE id = ?', [(int) $ev['user_id']]); ?>
  <tr>
    <td><?= e($ev['id']) ?></td>
    <td><?= e($owner['name'] ?? 'unknown') ?><br><span class="muted"><?= e($owner['email'] ?? '') ?></span></td>
    <td><?= e($ev['message'] !== '' ? $ev['message'] : '-') ?></td>
    <td class="muted">
      <?php if ($ev['last_lat'] !== null && $ev['last_lng'] !== null): ?>
        <a href="https://www.openstreetmap.org/?mlat=<?= e($ev['last_lat']) ?>&mlon=<?= e($ev['last_lng']) ?>#map=15/<?= e($ev['last_lat']) ?>/<?= e($ev['last_lng']) ?>"
           target="_blank" rel="noopener noreferrer">View on OSM</a>
      <?php else: ?>No position yet<?php endif; ?>
    </td>
    <td>
      <span class="badge <?= $ev['status'] === 'resolved' ? 'good' : 'bad' ?>"><?= e($ev['status']) ?></span>
    </td>
    <td class="muted"><?= e($ev['created_at']) ?></td>
    <td>
      <?php if ($ev['status'] !== 'resolved'): ?>
        <form method="post" action="sos.php">
          <?= csrf_field() ?>
          <input type="hidden" name="id" value="<?= (int) $ev['id'] ?>">
          <button class="primary">Resolve SOS</button>
        </form>
      <?php endif; ?>
    </td>
  </tr>
<?php endforeach; ?>
<?php if ($events === []): ?><tr><td colspan="7" class="muted">No SOS alerts.</td></tr><?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
