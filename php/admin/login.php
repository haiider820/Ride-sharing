<?php
/** Admin sign-in (session-based, separate from the API's JWT). */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/totp.php';
require_once __DIR__ . '/includes/audit.php';

/**
 * Server-side login throttle in the rate_limits table (session-based
 * throttling resets with a fresh cookie, so it throttled nobody).
 * Two keys: per IP+email (5 failures / 15 min) and per IP alone
 * (20 / 15 min, blunts credential stuffing across accounts).
 */
function admin_login_blocked(string $ip, string $email): bool
{
    foreach ([['admin_login:' . $ip . ':' . hash('sha256', $email), 5],
              ['admin_login_ip:' . $ip, 20]] as [$key, $max]) {
        $row = fetch_one(
            'SELECT counter, window_start FROM rate_limits WHERE limit_key = ?',
            [mb_substr($key, 0, 120)]
        );
        if ($row !== null
            && strtotime((string) $row['window_start']) + 900 > time()
            && (int) $row['counter'] >= $max) {
            return true;
        }
    }
    return false;
}

function admin_login_record_failure(string $ip, string $email): void
{
    foreach (['admin_login:' . $ip . ':' . hash('sha256', $email),
              'admin_login_ip:' . $ip] as $key) {
        $key = mb_substr($key, 0, 120);
        $row = fetch_one(
            'SELECT window_start FROM rate_limits WHERE limit_key = ?',
            [$key]
        );
        if ($row === null || strtotime((string) $row['window_start']) + 900 <= time()) {
            q(
                'INSERT INTO rate_limits (limit_key, counter, window_start)
                 VALUES (?, 1, NOW())
                 ON DUPLICATE KEY UPDATE counter = 1, window_start = NOW()',
                [$key]
            );
        } else {
            q('UPDATE rate_limits SET counter = counter + 1 WHERE limit_key = ?', [$key]);
        }
    }
}

function admin_login_clear_failures(string $ip, string $email): void
{
    q(
        'DELETE FROM rate_limits WHERE limit_key = ?',
        [mb_substr('admin_login:' . $ip . ':' . hash('sha256', $email), 0, 120)]
    );
}

if (admin_user() !== null) {
    header('Location: index.php');
    exit;
}

$error = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $email = strtolower(trim((string) ($_POST['email'] ?? '')));
    $password = (string) ($_POST['password'] ?? '');
    $ip = (string) ($_SERVER['REMOTE_ADDR'] ?? 'cli');
    if (admin_login_blocked($ip, $email)) {
        $error = 'Too many attempts. Try again in a few minutes.';
        admin_audit('admin.login_blocked', 'user', null, $email);
    } else {
        $user = fetch_one(
            "SELECT * FROM users WHERE email = ? AND role = 'admin'",
            [$email]
        );
        $passwordOk = $user !== null
            && !(int) $user['is_suspended']
            && password_verify($password, (string) $user['password_hash']);
        // TOTP second factor, only for admins who enrolled (columns
        // arrive with migrate_auth_sos_admin.sql; absent = not enrolled,
        // so nobody is locked out before the migration runs).
        $totpRequired = $passwordOk
            && !empty($user['admin_totp_enabled'])
            && !empty($user['admin_totp_secret']);
        $totpOk = !$totpRequired
            || totp_verify((string) $user['admin_totp_secret'], (string) ($_POST['totp'] ?? ''));
        if ($passwordOk && $totpOk) {
            session_regenerate_id(true);
            $_SESSION['admin_id'] = (int) $user['id'];
            admin_login_clear_failures($ip, $email);
            admin_audit('admin.login', 'user', $user['id'], $email, (int) $user['id']);
            header('Location: index.php');
            exit;
        }
        admin_login_record_failure($ip, $email);
        admin_audit(
            'admin.login_failed',
            'user',
            $user['id'] ?? null,
            $email . ($passwordOk ? ' (bad/missing TOTP code)' : ''),
            isset($user['id']) ? (int) $user['id'] : null
        );
        usleep(300000);
        $error = $passwordOk
            ? 'Enter the 6-digit code from your authenticator app.'
            : 'Incorrect email or password.';
    }
}
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Sign in · Safar Admin</title>
<link rel="icon" href="/brand/safar_icon.png">
<style>
:root { --bg:#f5f5f7; --card:#fff; --ink:#1c1c1e; --muted:#55555a; --line:#e4e4e9;
        --line-2:#d8d8de; --brand:#1c1c1e; --brand-strong:#000; --bronze:#c79a4b;
        --bad:#b42318; --bad-bg:#fef3f2; }
* { box-sizing:border-box; }
body { margin:0; font-family:system-ui,-apple-system,'Segoe UI',Roboto,Arial,sans-serif;
       background:radial-gradient(900px 460px at 12% -10%, #f4ecdd 0%, transparent 60%),
                  radial-gradient(800px 460px at 112% 110%, #eeeeF2 0%, transparent 55%), var(--bg);
       color:var(--ink); font-size:14px; line-height:1.5; -webkit-font-smoothing:antialiased; }
.login-wrap { min-height:100vh; display:flex; align-items:center; justify-content:center; padding:20px; }
.login { width:390px; max-width:100%; background:var(--card); border:1px solid var(--line);
         border-radius:20px; padding:30px; box-shadow:0 12px 32px rgba(16,24,40,.10); }
.login .mark { height:34px; width:auto; margin-bottom:18px; display:block; }
.login h1 { font-size:20px; margin:0 0 4px; font-weight:650; letter-spacing:-.01em; }
.login .sub { color:var(--muted); font-size:13px; margin:0 0 18px; }
.login label { display:block; font-size:12.5px; font-weight:600; margin:14px 0 6px; }
.login input { width:100%; font:inherit; font-size:14px; height:40px; padding:0 12px;
               border:1px solid var(--line-2); border-radius:10px; background:#fff; color:var(--ink);
               box-shadow:0 1px 2px rgba(16,24,40,.04); transition:border-color .12s, box-shadow .12s; }
.login input::placeholder { color:#98a2b3; }
.login .pw { position: relative; }
.login .pw input { padding-right: 58px; }
.login .eye {
  position: absolute;
  right: 6px;
  top: 50%;
  transform: translateY(-50%);
  width: auto;
  height: 30px;
  margin: 0;
  padding: 0 8px;
  border: 0;
  background: transparent;
  box-shadow: none;
  color: var(--muted);
  font: inherit;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}
.login .eye:hover { color: var(--ink); background: transparent; }
.login input:focus { outline:none; border-color:var(--brand); box-shadow:0 0 0 3px rgba(28,28,30,.14); }
.login button { width:100%; margin-top:20px; height:42px; font:inherit; font-size:14px; font-weight:600;
                border:0; border-radius:999px; background:var(--brand); color:#fff; cursor:pointer;
                box-shadow:0 1px 2px rgba(16,24,40,.18); transition:background .12s; }
.login button:hover { background:var(--brand-strong); }
.login button:focus-visible { outline:none; box-shadow:0 0 0 3px rgba(199,154,75,.4); }
.login .foot { margin-top:16px; font-size:12px; color:var(--muted); text-align:center; }
.err { display:flex; gap:8px; background:var(--bad-bg); color:var(--bad); border:1px solid #fecdca;
       padding:10px 13px; border-radius:9px; margin-bottom:6px; font-size:13.5px; }
.err::before { content:'!'; font-weight:700; }
</style>
</head>
<body>
<div class="login-wrap">
  <form class="login" method="post" action="login.php">
    <img class="mark" src="/brand/safar_wordmark_dark.png" alt="Safar" />
    <h1>Safar Admin</h1>
    <p class="sub">Staff sign-in. Admin accounts only.</p>
    <?php if ($error !== ''): ?><div class="err" role="alert"><?= e($error) ?></div><?php endif; ?>
    <?= csrf_field() ?>
    <label for="email">Email</label>
    <input id="email" type="email" name="email" placeholder="you@co-ride.app"
           autocomplete="username" required autofocus>
    <label for="password">Password</label>
    <div class="pw">
      <input id="password" type="password" name="password" placeholder="Your password"
             autocomplete="current-password" required>
      <button type="button" class="eye" id="eye" aria-label="Show password">Show</button>
    </div>
    <label for="totp">Authenticator code <span style="font-weight:400">(only if 2FA is enabled)</span></label>
    <input id="totp" type="text" name="totp" placeholder="123456" inputmode="numeric"
           autocomplete="one-time-code" maxlength="6">
    <button type="submit">Sign in</button>
    <div class="foot">Authorised staff only · actions are logged</div>
  </form>
</div>
<script>
  const pw = document.getElementById('password');
  const eye = document.getElementById('eye');
  eye.addEventListener('click', () => {
    const show = pw.type === 'password';
    pw.type = show ? 'text' : 'password';
    eye.textContent = show ? 'Hide' : 'Show';
    eye.setAttribute('aria-label', show ? 'Hide password' : 'Show password');
  });
</script>
</body>
</html>
