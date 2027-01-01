<?php
/**
 * Admin account security: TOTP two-factor enrolment.
 *
 * Enrol: a pending secret is generated into the session and shown once
 * (secret + otpauth URI for an authenticator app); entering a correct
 * code saves it and enables 2FA for the next sign-in. Disable requires
 * the account password plus a current code.
 */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/totp.php';
require_once __DIR__ . '/includes/audit.php';

$admin = require_admin_session();
$enabled = !empty($admin['admin_totp_enabled']) && !empty($admin['admin_totp_secret']);
$columnsReady = array_key_exists('admin_totp_enabled', $admin);
$message = '';
$error = '';

if ($_SERVER['REQUEST_METHOD'] === 'POST' && $columnsReady) {
    csrf_check();
    $action = (string) ($_POST['action'] ?? '');
    if ($action === 'enable' && !$enabled) {
        $pending = (string) ($_SESSION['totp_pending_secret'] ?? '');
        if ($pending !== '' && totp_verify($pending, (string) ($_POST['totp'] ?? ''))) {
            update_row('users', (int) $admin['id'], [
                'admin_totp_secret' => $pending,
                'admin_totp_enabled' => 1,
            ]);
            unset($_SESSION['totp_pending_secret']);
            admin_audit('admin.totp_enabled', 'user', $admin['id']);
            $enabled = true;
            $message = 'Two-factor authentication is on. Your next sign-in will ask for a code.';
        } else {
            $error = 'That code did not match. Check the app and try again.';
        }
    } elseif ($action === 'disable' && $enabled) {
        $passwordOk = password_verify(
            (string) ($_POST['password'] ?? ''),
            (string) $admin['password_hash']
        );
        $codeOk = totp_verify(
            (string) $admin['admin_totp_secret'],
            (string) ($_POST['totp'] ?? '')
        );
        if ($passwordOk && $codeOk) {
            update_row('users', (int) $admin['id'], [
                'admin_totp_secret' => null,
                'admin_totp_enabled' => 0,
            ]);
            admin_audit('admin.totp_disabled', 'user', $admin['id']);
            $enabled = false;
            $message = 'Two-factor authentication is off.';
        } else {
            $error = 'Password or code did not match; 2FA stays on.';
        }
    }
}

$pendingSecret = '';
if ($columnsReady && !$enabled) {
    if (empty($_SESSION['totp_pending_secret'])) {
        $_SESSION['totp_pending_secret'] = totp_generate_secret();
    }
    $pendingSecret = (string) $_SESSION['totp_pending_secret'];
}

$page = 'security';
$title = 'Security';
require __DIR__ . '/includes/header.php';
?>
<?php if ($message !== ''): ?><div class="ok"><?= e($message) ?></div><?php endif; ?>
<?php if ($error !== ''): ?><div class="err" role="alert"><?= e($error) ?></div><?php endif; ?>

<div class="panel">
  <div class="panel-head">
    <h2>Two-factor authentication</h2>
    <span class="badge <?= $enabled ? 'good' : 'warn' ?>"><?= $enabled ? 'On' : 'Off' ?></span>
  </div>
  <?php if (!$columnsReady): ?>
    <p class="muted">
      Run <code>php/migrate_auth_sos_admin.sql</code> first - the TOTP
      columns do not exist in this database yet.
    </p>
  <?php elseif ($enabled): ?>
    <p class="muted">
      Sign-in asks for a 6-digit authenticator code after your password.
      To turn it off, confirm your password and a current code.
    </p>
    <form method="post" action="security.php">
      <?= csrf_field() ?>
      <input type="hidden" name="action" value="disable">
      <div class="form-grid">
        <div class="field">
          <label for="password">Password</label>
          <input id="password" type="password" name="password"
                 autocomplete="current-password" required>
        </div>
        <div class="field">
          <label for="totp-off">Authenticator code</label>
          <input id="totp-off" type="text" name="totp" placeholder="123456"
                 inputmode="numeric" autocomplete="one-time-code" maxlength="6" required>
        </div>
      </div>
      <div class="form-actions">
        <button class="danger" type="submit">Turn off 2FA</button>
      </div>
    </form>
  <?php else: ?>
    <p class="muted">
      Add this secret to your authenticator app (Google Authenticator,
      Authy, 1Password), then enter the 6-digit code it shows to switch
      2FA on. The secret is shown only during enrolment - keep it private.
    </p>
    <div class="form-grid">
      <div class="field">
        <label for="secret">Secret key</label>
        <input id="secret" type="text" readonly value="<?= e($pendingSecret) ?>">
        <div class="hint">Type or paste this into the app as a manual entry.</div>
      </div>
      <div class="field">
        <label for="uri">otpauth URI</label>
        <input id="uri" type="text" readonly
               value="<?= e(totp_otpauth_uri($pendingSecret, (string) $admin['email'])) ?>">
        <div class="hint">For QR generators and password managers.</div>
      </div>
    </div>
    <form method="post" action="security.php">
      <?= csrf_field() ?>
      <input type="hidden" name="action" value="enable">
      <div class="form-grid" style="margin-top:16px">
        <div class="field">
          <label for="totp-on">Code from your app</label>
          <input id="totp-on" type="text" name="totp" placeholder="123456"
                 inputmode="numeric" autocomplete="one-time-code" maxlength="6" required>
        </div>
      </div>
      <div class="form-actions">
        <button class="primary" type="submit">Turn on 2FA</button>
      </div>
    </form>
  <?php endif; ?>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
