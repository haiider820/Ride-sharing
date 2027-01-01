<?php
/** Handle user actions from users.php: suspend, role, wallet. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';
require_once dirname(__DIR__) . '/api/lib/ledger.php';

$admin = require_admin_session();
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    header('Location: users.php');
    exit;
}
csrf_check();

$id = (int) ($_POST['id'] ?? 0);
$action = (string) ($_POST['action'] ?? '');
$user = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);
if ($user === null) {
    header('Location: users.php');
    exit;
}

if ($id === (int) $admin['id'] && in_array($action, ['suspend', 'role'], true)) {
    header('Location: users.php?msg=self');
    exit;
}

switch ($action) {
    case 'suspend':
        update_row('users', $id, ['is_suspended' => (int) $user['is_suspended'] ? 0 : 1]);
        admin_audit(
            (int) $user['is_suspended'] ? 'user.unsuspend' : 'user.suspend',
            'user', $id, (string) $user['email']
        );
        header('Location: users.php?msg=suspend');
        break;
    case 'role':
        update_row('users', $id, ['role' => $user['role'] === 'admin' ? 'user' : 'admin']);
        admin_audit('user.role', 'user', $id,
            $user['email'] . ' -> ' . ($user['role'] === 'admin' ? 'user' : 'admin'));
        header('Location: users.php?msg=role');
        break;
    case 'wallet':
        $delta = round((float) ($_POST['amount'] ?? 0), 2);
        $newBalance = max(0.0, round((float) $user['wallet_balance'] + $delta, 2));
        update_row('users', $id, ['wallet_balance' => $newBalance]);
        $deltaPaisa = rupees_to_paisa($newBalance)
            - rupees_to_paisa((float) $user['wallet_balance']);
        if ($deltaPaisa !== 0) {
            ledger_record(db(), $id, 'admin_adjustment', $deltaPaisa,
                rupees_to_paisa($newBalance), 'user', $id, (int) $admin['id']);
        }
        admin_audit('user.wallet_delta', 'user', $id,
            $user['email'] . ' delta ' . $delta);
        header('Location: users.php?msg=wallet');
        break;
    default:
        header('Location: users.php');
}
exit;
