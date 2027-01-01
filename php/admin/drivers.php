<?php
/** Driver applications: review documents, approve or reject. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';

$admin = require_admin_session();

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $id = (int) ($_POST['id'] ?? 0);
    $action = (string) ($_POST['action'] ?? '');
    $user = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);
    if ($user !== null && in_array($action, ['approve', 'reject'], true)) {
        update_row('users', $id, $action === 'approve'
            ? ['driver_status' => 'approved', 'is_driver_verified' => 1]
            : ['driver_status' => 'rejected', 'is_driver_verified' => 0]);
        admin_audit('driver.' . $action, 'user', $id, (string) $user['email']);
    }
    header('Location: drivers.php?status=' . urlencode((string) ($_GET['status'] ?? 'pending')));
    exit;
}

$status = (string) ($_GET['status'] ?? 'pending');
if (!in_array($status, ['pending', 'approved', 'rejected', 'none'], true)) {
    $status = 'pending';
}
$drivers = fetch_all(
    'SELECT * FROM users WHERE driver_status = ? ORDER BY created_at DESC LIMIT 200',
    [$status]
);

$page = 'drivers';
$title = 'Drivers';
require __DIR__ . '/includes/header.php';
?>
<div class="filters">
  <?php foreach (['pending', 'approved', 'rejected', 'none'] as $s): ?>
    <a class="btn <?= $s === $status ? 'on' : '' ?>" href="drivers.php?status=<?= e($s) ?>">
      <?= e(ucfirst($s)) ?>
    </a>
  <?php endforeach; ?>
</div>

<div class="panel">
<table>
<thead>
<tr><th>Driver</th><th>Vehicle</th><th>Documents</th><th>Applied</th><th>Actions</th></tr>
</thead>
<tbody>
<?php foreach ($drivers as $d): ?>
<tr>
  <td>
    <strong><?= e($d['name']) ?></strong><br>
    <span class="muted"><?= e($d['email']) ?></span>
  </td>
  <td>
    <?= e($d['vehicle_type'] ?? 'car') ?> · <?= e($d['vehicle_model'] ?? '-') ?><br>
    <span class="muted">Licence: <?= e($d['licence_number'] ?? '-') ?></span>
  </td>
  <td class="muted">
    <?php
      $idDoc = (string) ($d['id_doc_url'] ?? '');
      $licDoc = (string) ($d['licence_doc_url'] ?? '');
      $docHref = fn (string $u): string => str_starts_with($u, '/photos/') ? '/api' . $u : $u;
    ?>
    <?php if ($idDoc !== ''): ?>
      <a href="<?= e($docHref($idDoc)) ?>" target="_blank" rel="noopener noreferrer">ID document</a><br>
    <?php else: ?>No ID document<br><?php endif; ?>
    <?php if ($licDoc !== ''): ?>
      <a href="<?= e($docHref($licDoc)) ?>" target="_blank" rel="noopener noreferrer">Licence document</a>
    <?php else: ?>No licence document<?php endif; ?>
  </td>
  <td class="muted"><?= e($d['created_at']) ?></td>
  <td>
    <?php if ($status === 'pending'): ?>
      <div class="actions">
        <form method="post" action="drivers.php?status=pending">
          <?= csrf_field() ?>
          <input type="hidden" name="id" value="<?= (int) $d['id'] ?>">
          <input type="hidden" name="action" value="approve">
          <button class="primary">Approve</button>
        </form>
        <form method="post" action="drivers.php?status=pending">
          <?= csrf_field() ?>
          <input type="hidden" name="id" value="<?= (int) $d['id'] ?>">
          <input type="hidden" name="action" value="reject">
          <button class="danger">Reject</button>
        </form>
      </div>
    <?php else: ?>
      <span class="badge <?= $status === 'approved' ? 'good' : 'muted' ?>"><?= e($status) ?></span>
    <?php endif; ?>
  </td>
</tr>
<?php endforeach; ?>
<?php if ($drivers === []): ?>
<tr><td colspan="5" class="muted">No drivers with status "<?= e($status) ?>".</td></tr>
<?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
