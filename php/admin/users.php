<?php
/** User accounts: search, filter, suspend, role and wallet changes. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';

$admin = require_admin_session();

$query = trim((string) ($_GET['q'] ?? ''));
$role = trim((string) ($_GET['role'] ?? ''));
$driver = trim((string) ($_GET['driver_status'] ?? ''));
$where = ['1 = 1'];
$params = [];
if ($query !== '') {
    $where[] = '(name LIKE ? OR email LIKE ?)';
    $params[] = '%' . $query . '%';
    $params[] = '%' . $query . '%';
}
if ($role !== '') {
    $where[] = 'role = ?';
    $params[] = $role;
}
if ($driver !== '') {
    $where[] = 'driver_status = ?';
    $params[] = $driver;
}
$users = fetch_all(
    'SELECT * FROM users WHERE ' . implode(' AND ', $where) . ' ORDER BY created_at DESC LIMIT 200',
    $params
);
$notice = match ($_GET['msg'] ?? '') {
    'wallet' => 'Wallet updated.',
    'role' => 'Role updated.',
    'suspend' => 'Account updated.',
    'self' => 'You cannot suspend or demote your own account.',
    default => '',
};

$page = 'users';
$title = 'Users';
require __DIR__ . '/includes/header.php';
?>
<?php if ($notice !== ''): ?><div class="ok"><?= e($notice) ?></div><?php endif; ?>
<form class="filters" method="get" action="users.php">
  <input type="text" name="q" placeholder="Search name or email" value="<?= e($query) ?>">
  <select name="role">
    <option value="">Any role</option>
    <?php foreach (['user', 'admin'] as $r): ?>
      <option value="<?= e($r) ?>" <?= $role === $r ? 'selected' : '' ?>><?= e($r) ?></option>
    <?php endforeach; ?>
  </select>
  <select name="driver_status">
    <option value="">Any driver status</option>
    <?php foreach (['none', 'pending', 'approved', 'rejected'] as $d): ?>
      <option value="<?= e($d) ?>" <?= $driver === $d ? 'selected' : '' ?>><?= e($d) ?></option>
    <?php endforeach; ?>
  </select>
  <button class="primary" type="submit">Search</button>
</form>

<div class="panel">
<table>
<thead>
<tr><th>ID</th><th>User</th><th>Role</th><th>Driver</th><th>Wallet</th><th>Joined</th><th>Actions</th></tr>
</thead>
<tbody>
<?php foreach ($users as $u): ?>
<tr>
  <td><?= e($u['id']) ?></td>
  <td>
    <strong><?= e($u['name']) ?></strong>
    <?php if ((int) $u['is_suspended']): ?><span class="badge bad">Suspended</span><?php endif; ?>
    <br><span class="muted"><?= e($u['email']) ?></span>
  </td>
  <td><span class="badge <?= $u['role'] === 'admin' ? 'info' : 'muted' ?>"><?= e($u['role']) ?></span></td>
  <td>
    <span class="badge <?= $u['driver_status'] === 'approved' ? 'good' : 'muted' ?>"><?= e($u['driver_status']) ?></span>
  </td>
  <td>Rs <?= e(number_format((float) $u['wallet_balance'], 0)) ?></td>
  <td class="muted"><?= e($u['created_at']) ?></td>
  <td>
    <form class="inline" method="post" action="users_action.php">
      <?= csrf_field() ?>
      <input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
      <input type="hidden" name="action" value="suspend">
      <button class="<?= (int) $u['is_suspended'] ? '' : 'danger' ?>">
        <?= (int) $u['is_suspended'] ? 'Unsuspend' : 'Suspend' ?>
      </button>
    </form>
    <form class="inline" method="post" action="users_action.php">
      <?= csrf_field() ?>
      <input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
      <input type="hidden" name="action" value="role">
      <button><?= $u['role'] === 'admin' ? 'Remove admin' : 'Make admin' ?></button>
    </form>
    <form class="inline" method="post" action="users_action.php">
      <?= csrf_field() ?>
      <input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
      <input type="hidden" name="action" value="wallet">
      <input type="number" name="amount" step="0.01" placeholder="+/- Rs" style="width:90px">
      <button>Wallet</button>
    </form>
  </td>
</tr>
<?php endforeach; ?>
<?php if ($users === []): ?>
<tr><td colspan="7" class="muted">No users match.</td></tr>
<?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
