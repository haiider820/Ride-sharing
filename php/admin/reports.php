<?php
/** Reports: read details, leave a note, resolve or dismiss. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';

$admin = require_admin_session();

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $id = (int) ($_POST['id'] ?? 0);
    $decision = (string) ($_POST['decision'] ?? '');
    $note = trim((string) ($_POST['admin_note'] ?? ''));
    if ($id > 0 && in_array($decision, ['resolved', 'dismissed'], true)) {
        update_row('reports', $id, [
            'status' => $decision,
            'admin_note' => mb_substr($note, 0, 500),
        ]);
        admin_audit('report.' . $decision, 'report', $id);
    }
    header('Location: reports.php?status=' . urlencode((string) ($_GET['status'] ?? 'open')));
    exit;
}

$status = (string) ($_GET['status'] ?? 'open');
$allowed = ['open', 'resolved', 'dismissed', 'all'];
if (!in_array($status, $allowed, true)) {
    $status = 'open';
}
$reports = $status === 'all'
    ? fetch_all('SELECT * FROM reports ORDER BY created_at DESC LIMIT 200')
    : fetch_all('SELECT * FROM reports WHERE status = ? ORDER BY created_at DESC LIMIT 200', [$status]);

$page = 'reports';
$title = 'Reports';
require __DIR__ . '/includes/header.php';
?>
<div class="filters">
  <?php foreach ($allowed as $s): ?>
    <a class="btn <?= $s === $status ? 'on' : '' ?>" href="reports.php?status=<?= e($s) ?>"><?= e(ucfirst($s)) ?></a>
  <?php endforeach; ?>
</div>

<?php foreach ($reports as $r): ?>
  <?php
    $reporter = fetch_one('SELECT name FROM users WHERE id = ?', [(int) $r['reporter_id']]);
    $reported = fetch_one('SELECT name FROM users WHERE id = ?', [(int) $r['reported_user_id']]);
  ?>
  <div class="panel">
    <div style="display:flex;justify-content:space-between;align-items:center">
      <strong><?= e($r['reason']) ?></strong>
      <span class="badge <?= $r['status'] === 'open' ? 'bad' : 'muted' ?>"><?= e($r['status']) ?></span>
    </div>
    <p class="muted" style="margin:8px 0">
      <?= e($reporter['name'] ?? 'unknown') ?> reported <?= e($reported['name'] ?? 'unknown') ?>
      <?= $r['ride_status_id'] !== null ? ' · ride #' . e($r['ride_status_id']) : '' ?>
      · <?= e($r['created_at']) ?>
    </p>
    <?php if ($r['details'] !== ''): ?><p><?= e($r['details']) ?></p><?php endif; ?>
    <?php if ($r['status'] === 'open'): ?>
      <form method="post" action="reports.php?status=<?= e($status) ?>" class="form-row">
        <?= csrf_field() ?>
        <input type="hidden" name="id" value="<?= (int) $r['id'] ?>">
        <input type="text" name="admin_note" placeholder="Admin note (optional)" maxlength="500" aria-label="Admin note">
        <button class="primary" name="decision" value="resolved">Resolve</button>
        <button class="ghost" name="decision" value="dismissed">Dismiss</button>
      </form>
    <?php elseif ($r['admin_note'] !== ''): ?>
      <p class="muted">Admin note: <?= e($r['admin_note']) ?></p>
    <?php endif; ?>
  </div>
<?php endforeach; ?>
<?php if ($reports === []): ?><div class="panel muted">No reports with status "<?= e($status) ?>".</div><?php endif; ?>
<?php require __DIR__ . '/includes/footer.php'; ?>
