<?php
/** Admin sign-in (session-based, separate from the API's JWT). */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';

if (admin_user() !== null) {
    header('Location: index.php');
    exit;
}

$error = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    // Simple session-based throttle: 5 failures, then a 5 minute pause.
    $blockedUntil = (int) ($_SESSION['login_blocked_until'] ?? 0);
    if ($blockedUntil > time()) {
        $error = 'Too many attempts. Try again in a few minutes.';
    } else {
        $email = strtolower(trim((string) ($_POST['email'] ?? '')));
        $password = (string) ($_POST['password'] ?? '');
        $user = fetch_one(
            "SELECT * FROM users WHERE email = ? AND role = 'admin'",
            [$email]
        );
        if ($user !== null
            && !(int) $user['is_suspended']
            && password_verify($password, (string) $user['password_hash'])) {
            session_regenerate_id(true);
            $_SESSION['admin_id'] = (int) $user['id'];
            unset($_SESSION['login_attempts'], $_SESSION['login_blocked_until']);
            header('Location: index.php');
            exit;
        }
        $_SESSION['login_attempts'] = (int) ($_SESSION['login_attempts'] ?? 0) + 1;
        if ($_SESSION['login_attempts'] >= 5) {
            $_SESSION['login_blocked_until'] = time() + 300;
            $_SESSION['login_attempts'] = 0;
        }
        usleep(300000);
        $error = 'Incorrect email or password.';
    }
}
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Sign in · CO-Ride Admin</title>
<style>
body { margin:0; font-family:system-ui,'Segoe UI',Roboto,Arial,sans-serif; background:#f4f5f7; color:#1c2333; }
.login-wrap { min-height:100vh; display:flex; align-items:center; justify-content:center; }
.login { width:360px; background:#fff; border:1px solid #e5e7eb; border-radius:14px; padding:28px; }
.login h1 { font-size:20px; margin:0 0 6px; }
.login p { color:#6b7280; font-size:13px; margin:0 0 10px; }
.login label { display:block; font-size:13px; color:#6b7280; margin:14px 0 4px; }
.login input { width:100%; box-sizing:border-box; font:inherit; padding:9px 10px; border:1px solid #e5e7eb; border-radius:8px; }
.login button { width:100%; margin-top:20px; padding:10px; font:inherit; font-weight:600; border:0; border-radius:8px; background:#ff8a3d; color:#fff; cursor:pointer; }
.err { background:#fee2e2; color:#b91c1c; padding:9px 12px; border-radius:8px; margin-top:14px; font-size:14px; }
</style>
</head>
<body>
<div class="login-wrap">
  <form class="login" method="post" action="login.php">
    <h1>CO-Ride Admin</h1>
    <p>Staff sign-in. Admin accounts only.</p>
    <?php if ($error !== ''): ?><div class="err"><?= e($error) ?></div><?php endif; ?>
    <?= csrf_field() ?>
    <label for="email">Email</label>
    <input id="email" type="email" name="email" autocomplete="username" required>
    <label for="password">Password</label>
    <input id="password" type="password" name="password" autocomplete="current-password" required>
    <button type="submit">Sign in</button>
  </form>
</div>
</body>
</html>
