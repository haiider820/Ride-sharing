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

<form class="filters" method="get" action="users.php" role="search">
  <input type="text" name="q" placeholder="Search name or email" value="<?= e($query) ?>" aria-label="Search users">
  <select name="role" aria-label="Role">
    <option value="">Any role</option>
    <?php foreach (['user', 'admin'] as $r): ?>
      <option value="<?= e($r) ?>" <?= $role === $r ? 'selected' : '' ?>><?= e($r) ?></option>
    <?php endforeach; ?>
  </select>
  <select name="driver_status" aria-label="Driver status">
    <option value="">Any driver status</option>
    <?php foreach (['none', 'pending', 'approved', 'rejected'] as $d): ?>
      <option value="<?= e($d) ?>" <?= $driver === $d ? 'selected' : '' ?>><?= e($d) ?></option>
    <?php endforeach; ?>
  </select>
  <button class="primary" type="submit">Search</button>
  <a class="btn" href="users.php">Clear</a>
  <span class="filters-count"><?= count($users) ?> account<?= count($users) === 1 ? '' : 's' ?></span>
</form>

<div class="panel">
<table>
<thead>
<tr><th>User</th><th>Role</th><th>Driver</th><th class="right">Wallet</th><th>Joined</th><th class="right">Actions</th></tr>
</thead>
<tbody>
<?php foreach ($users as $u): ?>
  <?php
    $parts = preg_split('/\s+/', trim((string) $u['name'])) ?: [];
    $initials = strtoupper(
        substr($parts[0] ?? 'U', 0, 1) . substr($parts[1] ?? '', 0, 1)
    );
    $joined = strtotime((string) $u['created_at']);
    $driverKind = match ($u['driver_status']) {
        'approved' => 'good',
        'pending' => 'warn',
        'rejected' => 'bad',
        default => 'muted',
    };
  ?>
  <tr>
    <td>
      <div class="user-cell">
        <span class="avatar-sm <?= $u['role'] === 'admin' ? 'admin' : '' ?>"><?= e($initials) ?></span>
        <div>
          <strong><?= e($u['name']) ?></strong>
          <?php if ((int) $u['is_suspended']): ?><span class="badge bad">Suspended</span><?php endif; ?>
          <span class="muted block"><?= e($u['email']) ?></span>
        </div>
      </div>
      <span class="muted tiny">#<?= e($u['id']) ?></span>
    </td>
    <td><span class="badge <?= $u['role'] === 'admin' ? 'warn' : 'muted' ?>"><?= e($u['role']) ?></span></td>
    <td><span class="badge <?= $driverKind ?>"><?= e($u['driver_status']) ?></span></td>
    <td class="right tabular">Rs <?= e(number_format((float) $u['wallet_balance'], 0)) ?></td>
    <td class="muted nowrap">
      <?= $joined ? e(date('d M Y', $joined)) : e($u['created_at']) ?>
      <?php if ($joined): ?><br><span class="tiny"><?= e(date('g:i A', $joined)) ?></span><?php endif; ?>
    </td>
    <td class="right">
      <details class="row-menu">
        <summary aria-label="Actions for <?= e($u['name']) ?>" title="Actions">⋯</summary>
        <div class="row-menu-body">
          <form method="post" action="users_action.php">
            <?= csrf_field() ?>
            <input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
            <input type="hidden" name="action" value="suspend">
            <button class="<?= (int) $u['is_suspended'] ? '' : 'danger' ?>">
              <?= (int) $u['is_suspended'] ? 'Unsuspend' : 'Suspend' ?>
            </button>
          </form>
          <form method="post" action="users_action.php">
            <?= csrf_field() ?>
            <input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
            <input type="hidden" name="action" value="role">
            <button><?= $u['role'] === 'admin' ? 'Remove admin' : 'Make admin' ?></button>
          </form>
          <form method="post" action="users_action.php" class="wallet-form">
            <?= csrf_field() ?>
            <input type="hidden" name="id" value="<?= (int) $u['id'] ?>">
            <input type="hidden" name="action" value="wallet">
            <span class="rs">Rs</span>
            <input type="number" name="amount" step="0.01" placeholder="0" aria-label="Wallet adjustment">
            <button>Apply</button>
          </form>
        </div>
      </details>
    </td>
  </tr>
<?php endforeach; ?>
<?php if ($users === []): ?>
  <tr>
    <td colspan="6">
      <div class="empty">
        <strong>No accounts match</strong>
        <span>Try a different search, or clear the filters.</span>
      </div>
    </td>
  </tr>
<?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
