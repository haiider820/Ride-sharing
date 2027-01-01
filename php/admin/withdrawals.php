<?php
/** Withdrawal requests: an admin verifies before any money leaves a wallet. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';
require_once dirname(__DIR__) . '/api/lib/ledger.php';

$admin = require_admin_session();

$status = trim((string) ($_GET['status'] ?? 'pending'));
$allowed = ['pending', 'approved', 'rejected', 'all'];
if (!in_array($status, $allowed, true)) {
    $status = 'pending';
}

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $id = (int) ($_POST['id'] ?? 0);
    $action = (string) ($_POST['action'] ?? '');
    $note = trim((string) ($_POST['note'] ?? ''));
    $note = $note === '' ? null : mb_substr($note, 0, 300);
    $error = '';
    if ($id > 0 && in_array($action, ['approve', 'reject'], true)) {
        $pdo = db();
        $pdo->beginTransaction();
        try {
            $request = fetch_one(
                'SELECT * FROM withdrawal_requests WHERE id = ? FOR UPDATE',
                [$id]
            );
            if ($request === null || $request['status'] !== 'pending') {
                $error = 'That request was already decided.';
                $pdo->rollBack();
            } else {
                // Same money rules as the admin API: requests filed after
                // the hold migration already moved balance -> held, so
                // approve drains the hold and reject releases it. Legacy
                // requests (hold_applied = 0) debit on approve as before.
                $ownerId = (int) $request['user_id'];
                $amount = round((float) $request['amount'], 2);
                $held = (int) ($request['hold_applied'] ?? 0) === 1;
                $owner = fetch_one(
                    'SELECT wallet_balance, wallet_held FROM users WHERE id = ? FOR UPDATE',
                    [$ownerId]
                );
                $balance = (float) $owner['wallet_balance'];
                $ok = true;
                if ($action === 'approve') {
                    if ($held) {
                        $pay = q(
                            'UPDATE users SET wallet_held = wallet_held - ?
                             WHERE id = ? AND wallet_held >= ?',
                            [$amount, $ownerId, $amount]
                        );
                        $ok = $pay->rowCount() === 1;
                        if ($ok) {
                            ledger_record($pdo, $ownerId, 'withdrawal_payout', 0,
                                rupees_to_paisa($balance), 'withdrawal', $id, (int) $admin['id']);
                        }
                    } else {
                        $pay = q(
                            'UPDATE users SET wallet_balance = wallet_balance - ?
                             WHERE id = ? AND wallet_balance >= ?',
                            [$amount, $ownerId, $amount]
                        );
                        $ok = $pay->rowCount() === 1;
                        if ($ok) {
                            ledger_record($pdo, $ownerId, 'withdrawal_payout',
                                -rupees_to_paisa($amount),
                                rupees_to_paisa($balance - $amount),
                                'withdrawal', $id, (int) $admin['id']);
                        }
                    }
                    if (!$ok) {
                        $error = 'The user no longer has enough balance.';
                        $pdo->rollBack();
                    } else {
                        insert_row('payments', [
                            'ride_status_id' => null,
                            'payer_id' => $ownerId,
                            'payee_id' => null,
                            'amount' => -$amount,
                            'commission' => 0,
                            'method' => 'wallet',
                            'status' => 'paid',
                            'reference' => 'WDR-' . strtoupper(bin2hex(random_bytes(4))),
                        ]);
                    }
                } elseif ($held) {
                    $rel = q(
                        'UPDATE users
                         SET wallet_held = wallet_held - ?,
                             wallet_balance = wallet_balance + ?
                         WHERE id = ? AND wallet_held >= ?',
                        [$amount, $amount, $ownerId, $amount]
                    );
                    $ok = $rel->rowCount() === 1;
                    if ($ok) {
                        ledger_record($pdo, $ownerId, 'withdrawal_release',
                            rupees_to_paisa($amount),
                            rupees_to_paisa($balance + $amount),
                            'withdrawal', $id, (int) $admin['id']);
                    } else {
                        $error = 'Held funds for this request are missing.';
                        $pdo->rollBack();
                    }
                }
                if ($ok) {
                    q(
                        "UPDATE withdrawal_requests SET status = ?, note = ?, admin_id = ?, decided_at = NOW() WHERE id = ?",
                        [$action === 'approve' ? 'approved' : 'rejected', $note, (int) $admin['id'], $id]
                    );
                    $pdo->commit();
                    admin_audit('withdrawal.' . $action, 'withdrawal', $id,
                        'amount ' . $request['amount']);
                }
            }
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }
    }
    $_SESSION['withdraw_result'] = $error === '' ? 'ok' : $error;
    header('Location: withdrawals.php?status=' . urlencode($status));
    exit;
}

$result = $_SESSION['withdraw_result'] ?? '';
unset($_SESSION['withdraw_result']);

$rows = $status === 'all'
    ? fetch_all('SELECT * FROM withdrawal_requests ORDER BY created_at DESC LIMIT 300')
    : fetch_all(
        'SELECT * FROM withdrawal_requests WHERE status = ? ORDER BY created_at DESC LIMIT 300',
        [$status]
    );

$page = 'withdrawals';
$title = 'Withdrawals';
require __DIR__ . '/includes/header.php';
?>
<?php if ($result === 'ok'): ?><div class="ok">Decision saved.</div>
<?php elseif ($result !== ''): ?><div class="err"><?= e($result) ?></div><?php endif; ?>

<div class="filters">
  <?php foreach ($allowed as $s): ?>
    <a class="btn <?= $s === $status ? 'on' : '' ?>" href="withdrawals.php?status=<?= e($s) ?>">
      <?= e(ucfirst($s)) ?>
    </a>
  <?php endforeach; ?>
</div>

<div class="panel">
<table>
<thead>
<tr><th>ID</th><th>User</th><th>Amount</th><th>Status</th><th>Requested</th><th>Decided</th><th>Note</th><th></th></tr>
</thead>
<tbody>
<?php foreach ($rows as $w): ?>
  <?php $owner = fetch_one('SELECT name, email, wallet_balance FROM users WHERE id = ?', [(int) $w['user_id']]); ?>
  <tr>
    <td><?= e($w['id']) ?></td>
    <td><?= e($owner['name'] ?? 'unknown') ?><br><span class="muted"><?= e($owner['email'] ?? '') ?><br>Balance Rs <?= e(number_format((float) ($owner['wallet_balance'] ?? 0), 0)) ?></span></td>
    <td><strong>Rs <?= e(number_format((float) $w['amount'], 0)) ?></strong></td>
    <td>
      <span class="badge <?= $w['status'] === 'approved' ? 'good' : ($w['status'] === 'rejected' ? 'bad' : 'info') ?>"><?= e($w['status']) ?></span>
    </td>
    <td class="muted"><?= e($w['created_at']) ?></td>
    <td class="muted"><?= e($w['decided_at'] ?? '-') ?></td>
    <td class="muted"><?= e($w['note'] ?? '-') ?></td>
    <td>
      <?php if ($w['status'] === 'pending'): ?>
        <form method="post" action="withdrawals.php?status=<?= e($status) ?>" class="decision">
          <?= csrf_field() ?>
          <input type="hidden" name="id" value="<?= (int) $w['id'] ?>">
          <input type="text" name="note" placeholder="Decision note (optional)" maxlength="300" aria-label="Decision note">
          <div class="actions">
            <button class="primary" name="action" value="approve">Approve</button>
            <button class="danger" name="action" value="reject">Reject</button>
          </div>
        </form>
      <?php endif; ?>
    </td>
  </tr>
<?php endforeach; ?>
<?php if ($rows === []): ?><tr><td colspan="8" class="muted">No withdrawal requests with status "<?= e($status) ?>".</td></tr><?php endif; ?>
</tbody>
</table>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
