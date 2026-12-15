<?php
/**
 * Admin layout header. Pages set $page (nav key), $title and $admin before
 * including this file.
 */
$nav = [
    'index' => 'Overview',
    'users' => 'Users',
    'drivers' => 'Drivers',
    'rides' => 'Rides',
    'reports' => 'Reports',
    'sos' => 'SOS',
    'fares' => 'Fare rules',
    'payments' => 'Payments',
    'withdrawals' => 'Withdrawals',
];
$page = $page ?? 'index';
$title = $title ?? ($nav[$page] ?? 'Admin');
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title><?= e($title) ?> · CO-Ride Admin</title>
<style>
:root { --bg:#f4f5f7; --card:#fff; --ink:#1c2333; --muted:#6b7280; --line:#e5e7eb;
        --brand:#ff8a3d; --brand-ink:#7a3a10; --good:#15803d; --bad:#b91c1c; --info:#1d4ed8; }
* { box-sizing:border-box; }
body { margin:0; font-family:system-ui,'Segoe UI',Roboto,Arial,sans-serif; background:var(--bg); color:var(--ink); }
.top { display:flex; align-items:center; justify-content:space-between; padding:14px 24px;
       background:#12102b; color:#fff; }
.top a { color:#c7c3e6; text-decoration:none; margin-left:16px; }
.top a:hover { color:#fff; }
.brand { font-weight:700; letter-spacing:.4px; }
.brand span { color:var(--brand); }
.layout { display:flex; min-height:calc(100vh - 56px); }
.side { width:200px; background:#1a1733; padding:16px 0; flex-shrink:0; }
.side a { display:block; padding:10px 22px; color:#b9b5d6; text-decoration:none; font-size:14px;
          border-left:3px solid transparent; }
.side a:hover { background:#241f45; color:#fff; }
.side a.on { border-left-color:var(--brand); background:#241f45; color:#fff; font-weight:600; }
main { flex:1; padding:24px 32px; max-width:1200px; }
h1 { font-size:22px; margin:0 0 20px; }
h2 { font-size:16px; margin:24px 0 10px; }
.cards { display:flex; flex-wrap:wrap; gap:12px; }
.card { background:var(--card); border:1px solid var(--line); border-radius:10px; padding:14px 18px; min-width:150px; }
.card .n { font-size:22px; font-weight:700; margin-top:4px; }
.card .l { font-size:12px; color:var(--muted); text-transform:uppercase; letter-spacing:.4px; }
.panel { background:var(--card); border:1px solid var(--line); border-radius:10px; padding:18px; margin-top:16px; }
table { width:100%; border-collapse:collapse; font-size:14px; }
th, td { text-align:left; padding:9px 10px; border-bottom:1px solid var(--line); vertical-align:top; }
th { font-size:12px; text-transform:uppercase; letter-spacing:.4px; color:var(--muted); }
tr:last-child td { border-bottom:none; }
.badge { display:inline-block; padding:2px 8px; border-radius:999px; font-size:12px; font-weight:600; }
.badge.good { background:#dcfce7; color:var(--good); }
.badge.bad { background:#fee2e2; color:var(--bad); }
.badge.info { background:#dbeafe; color:var(--info); }
.badge.muted { background:#f3f4f6; color:var(--muted); }
form.inline { display:inline; }
button, .btn { font:inherit; font-size:13px; border:1px solid var(--line); background:#fff; color:var(--ink);
       padding:6px 12px; border-radius:8px; cursor:pointer; text-decoration:none; display:inline-block; }
button:hover { border-color:#c7cbd3; }
button.primary { background:var(--brand); border-color:var(--brand); color:#fff; font-weight:600; }
button.danger { color:var(--bad); border-color:#fecaca; }
button.ghost { color:var(--muted); }
input[type=text], input[type=email], input[type=password], input[type=number], select, textarea {
  font:inherit; padding:8px 10px; border:1px solid var(--line); border-radius:8px; background:#fff; }
.filters { display:flex; gap:8px; flex-wrap:wrap; align-items:center; margin-bottom:14px; }
.muted { color:var(--muted); font-size:13px; }
.ok { background:#dcfce7; color:var(--good); padding:9px 12px; border-radius:8px; margin-bottom:14px; font-size:14px; }
.err { background:#fee2e2; color:var(--bad); padding:9px 12px; border-radius:8px; margin-bottom:14px; font-size:14px; }
.login-wrap { min-height:100vh; display:flex; align-items:center; justify-content:center; }
.login { width:360px; background:#fff; border:1px solid var(--line); border-radius:14px; padding:28px; }
.login h1 { margin-bottom:18px; }
.login label { display:block; font-size:13px; color:var(--muted); margin:12px 0 4px; }
.login input { width:100%; }
.login button { width:100%; margin-top:18px; padding:10px; }
.grid2 { display:grid; grid-template-columns:repeat(auto-fill,minmax(230px,1fr)); gap:12px; }
.grid2 label { font-size:13px; color:var(--muted); display:block; margin-bottom:4px; }
.grid2 input { width:100%; }
</style>
</head>
<body>
<header class="top">
  <div class="brand">CO-Ride <span>Admin</span></div>
  <div>
    <?= e($admin['name']) ?>
    <a href="logout.php">Log out</a>
  </div>
</header>
<div class="layout">
<nav class="side">
  <?php foreach ($nav as $key => $label): ?>
    <a class="<?= $key === $page ? 'on' : '' ?>" href="<?= e($key) ?>.php"><?= e($label) ?></a>
  <?php endforeach; ?>
</nav>
<main>
<h1><?= e($title) ?></h1>
