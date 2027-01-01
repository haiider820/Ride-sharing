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
    'security' => 'Security',
];

// Grouped navigation: the sidebar reads as sections instead of one long list.
$navGroups = [
    'Overview' => ['index'],
    'People' => ['users', 'drivers'],
    'Operations' => ['rides', 'reports', 'sos'],
    'Money' => ['payments', 'withdrawals', 'fares'],
    'Account' => ['security'],
];

// Small stroke icons for the sidebar (inline SVG, no icon font or network).
$icons = [
    'index' => '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/>'
        . '<rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
    'users' => '<circle cx="9" cy="8" r="3.2"/><path d="M3.5 20c0-3 2.5-5 5.5-5s5.5 2 5.5 5"/>'
        . '<path d="M16 5.5a3 3 0 0 1 0 5.8"/><path d="M17.5 15.2c1.8.7 3 2.3 3 4.8"/>',
    'drivers' => '<path d="M4 16v-3l2-5h12l2 5v3"/><path d="M4 13h16"/>'
        . '<circle cx="7.5" cy="17.5" r="1.5"/><circle cx="16.5" cy="17.5" r="1.5"/>',
    'rides' => '<path d="M5 20V9a4 4 0 0 1 4-4h6"/><circle cx="5" cy="20" r="1.6"/>'
        . '<circle cx="18" cy="5" r="2"/><path d="M15 5h3v3"/>',
    'reports' => '<path d="M5 21V4"/><path d="M5 5h12l-2.5 4L17 13H5"/>',
    'sos' => '<path d="M12 3 22 20H2z"/><path d="M12 9v5"/><circle cx="12" cy="17" r=".6"/>',
    'fares' => '<path d="M3 12V4h8l9 9-7 7z"/><circle cx="8" cy="8" r="1.4"/>',
    'payments' => '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 10h18"/>',
    'security' => '<path d="M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z"/><path d="M9.5 12l2 2 3.5-4"/>',
    'withdrawals' => '<rect x="3" y="6" width="18" height="12" rx="2"/><circle cx="12" cy="12" r="2.5"/>'
        . '<path d="M6 9v6M18 9v6"/>',
];

$page = $page ?? 'index';
$title = $title ?? ($nav[$page] ?? 'Admin');
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title><?= e($title) ?> · Safar Admin</title>
<link rel="icon" href="/brand/safar_icon.png">
<style>
:root {
  --bg:#f5f6f8; --card:#fff; --ink:#101828; --muted:#667085; --line:#e4e7ec; --line-2:#d0d5dd;
  --brand:#1c1c1e; --brand-strong:#000000; --brand-soft:#f2f2f7; --brand-ink:#1c1c1e; --bronze:#c79a4b;
  --good:#067647; --good-bg:#ecfdf3; --bad:#b42318; --bad-bg:#fef3f2;
  --info:#175cd3; --info-bg:#eff8ff; --warn:#b54708; --warn-bg:#fffaeb;
  --side:#141126; --side-2:#1b1735; --side-ink:#a5a0c5; --side-label:#6f6a92;
  --radius:12px; --shadow:0 1px 2px rgba(16,24,40,.05), 0 1px 3px rgba(16,24,40,.1);
}
* { box-sizing:border-box; }
html { -webkit-text-size-adjust:100%; }
body { margin:0; font-family:system-ui,-apple-system,'Segoe UI',Roboto,Arial,sans-serif;
       background:var(--bg); color:var(--ink); font-size:14px; line-height:1.5;
       -webkit-font-smoothing:antialiased; }
a { color:var(--info); text-decoration:none; }
a:hover { text-decoration:underline; }
h1, h2 { letter-spacing:-.01em; }

/* --- Shell ------------------------------------------------------------ */
.layout { display:flex; min-height:100vh; }
.side { width:248px; flex-shrink:0; background:linear-gradient(180deg,var(--side-2),var(--side));
        color:var(--side-ink); display:flex; flex-direction:column; padding:0 0 18px;
        position:sticky; top:0; height:100vh; overflow-y:auto; }
.side-brand { display:flex; align-items:center; gap:11px; padding:20px 20px 16px;
              color:#fff; text-decoration:none; }
.side-brand:hover { text-decoration:none; }
.side-brand .brand-word { height:24px; width:auto; display:block; }
.side-brand .mark { width:34px; height:34px; flex-shrink:0; }
.side-brand .mark svg { width:34px; height:34px; display:block; }
.side-brand strong { display:block; font-size:15px; letter-spacing:.2px; line-height:1.2; }
.side-brand small { display:block; color:var(--side-label); font-size:11.5px; letter-spacing:.04em;
                    text-transform:uppercase; margin-top:2px; }
.side-nav { display:flex; flex-direction:column; }
.side-group { padding:6px 0; }
.side-group-label { display:block; padding:10px 22px 6px; font-size:10.5px; font-weight:700;
                    letter-spacing:.09em; text-transform:uppercase; color:var(--side-label); }
.side a.nav { display:flex; align-items:center; gap:11px; margin:1px 10px; padding:9px 12px;
              color:var(--side-ink); text-decoration:none; font-size:13.5px; border-radius:8px;
              transition:background .12s ease, color .12s ease; }
.side a.nav:hover { background:rgba(255,255,255,.06); color:#fff; text-decoration:none; }
.side a.nav.on { background:rgba(199,154,75,.14); color:#fff; font-weight:600;
                 box-shadow:inset 3px 0 0 var(--bronze); }
.side .ico { width:18px; height:18px; flex-shrink:0; display:inline-flex; opacity:.75; }
.side .ico svg { width:18px; height:18px; fill:none; stroke:currentColor; stroke-width:1.7;
                 stroke-linecap:round; stroke-linejoin:round; }
.side a.nav:hover .ico, .side a.nav.on .ico { opacity:1; }
.side a.nav.on .ico { color:var(--bronze); }

.content { flex:1; min-width:0; display:flex; flex-direction:column; }
.topbar { display:flex; align-items:center; justify-content:space-between; gap:16px;
          padding:0 32px; height:56px; background:rgba(255,255,255,.85); backdrop-filter:saturate(180%) blur(6px);
          border-bottom:1px solid var(--line); position:sticky; top:0; z-index:5; }
.crumbs { display:flex; align-items:center; gap:8px; color:var(--muted); font-size:13px; }
.crumbs a { color:var(--muted); }
.crumbs a:hover { color:var(--ink); }
.crumbs .sep { color:var(--line-2); }
.crumbs strong { color:var(--ink); font-weight:600; }
.top-right { display:flex; align-items:center; gap:14px; font-size:13px; }
.top-right .who { color:var(--muted); }
.top-right .who b { color:var(--ink); font-weight:600; }
main { flex:1; padding:28px 32px 56px; width:100%; max-width:1280px; }
.page-head { display:flex; align-items:flex-end; justify-content:space-between; gap:16px;
             margin:0 0 22px; flex-wrap:wrap; }
.page-head h1 { font-size:24px; line-height:1.25; margin:0; font-weight:650; }
.page-head .sub { margin:4px 0 0; color:var(--muted); font-size:13px; }
h2 { font-size:15px; margin:0 0 12px; font-weight:650; }

/* --- Cards & panels --------------------------------------------------- */
.cards { display:grid; grid-template-columns:repeat(auto-fill,minmax(190px,1fr)); gap:14px; }
.card { background:var(--card); border:1px solid var(--line); border-radius:var(--radius);
        padding:16px 18px; box-shadow:var(--shadow); }
.card .l { font-size:11.5px; color:var(--muted); text-transform:uppercase; letter-spacing:.05em;
           font-weight:600; }
.card .n { font-size:24px; font-weight:700; margin-top:6px; letter-spacing:-.02em; }
.panel { background:var(--card); border:1px solid var(--line); border-radius:var(--radius);
         padding:20px; margin-top:16px; box-shadow:var(--shadow); overflow-x:auto; }
.panel:first-of-type { margin-top:0; }
.panel > :last-child { margin-bottom:0; }
.panel-head { display:flex; align-items:center; justify-content:space-between; gap:12px;
              flex-wrap:wrap; margin-bottom:14px; }
.panel-head h2 { margin:0; }
.panel-head .meta { color:var(--muted); font-size:12.5px; }

/* --- Tables ----------------------------------------------------------- */
.table-scroll { overflow-x:auto; margin:0 -20px; padding:0 20px; }
table { width:100%; border-collapse:collapse; font-size:13.5px; }
th, td { text-align:left; padding:11px 12px; border-bottom:1px solid var(--line); vertical-align:top; }
th { font-size:11px; text-transform:uppercase; letter-spacing:.05em; color:var(--muted);
     font-weight:700; white-space:nowrap; background:#fafbfc; }
td { color:var(--ink); }
tbody tr:hover td { background:#fafbfc; }
tr:last-child td { border-bottom:none; }
td strong { font-weight:600; }
.num { font-variant-numeric:tabular-nums; }

/* --- Badges ----------------------------------------------------------- */
.badge { display:inline-flex; align-items:center; gap:5px; padding:2px 9px; border-radius:999px;
         font-size:11.5px; font-weight:600; line-height:1.6; text-transform:capitalize; white-space:nowrap; }
.badge::before { content:''; width:6px; height:6px; border-radius:50%; background:currentColor; opacity:.7; }
.badge.good { background:var(--good-bg); color:var(--good); }
.badge.bad { background:var(--bad-bg); color:var(--bad); }
.badge.info { background:var(--info-bg); color:var(--info); }
.badge.warn { background:var(--warn-bg); color:var(--warn); }
.badge.muted { background:#f2f4f7; color:var(--muted); }

/* --- Buttons ---------------------------------------------------------- */
button, .btn { font:inherit; font-size:13px; font-weight:500; height:34px; padding:0 13px;
       border:1px solid var(--line-2); background:#fff; color:var(--ink); border-radius:8px;
       cursor:pointer; text-decoration:none; display:inline-flex; align-items:center;
       justify-content:center; gap:6px; line-height:1; box-shadow:0 1px 2px rgba(16,24,40,.04);
       transition:background .12s ease, border-color .12s ease, color .12s ease; white-space:nowrap; }
button:hover, .btn:hover { background:#f9fafb; border-color:#b9c0ca; text-decoration:none; }
button:active, .btn:active { background:#f2f4f7; }
button.primary, .btn.primary { background:var(--brand); border-color:var(--brand); color:#fff;
       font-weight:600; box-shadow:0 1px 2px rgba(249,115,22,.25); }
button.primary:hover, .btn.primary:hover { background:var(--brand-strong); border-color:var(--brand-strong); }
button.danger { color:var(--bad); border-color:#fecdca; background:#fff; }
button.danger:hover { background:var(--bad-bg); border-color:#f97066; }
button.ghost { color:var(--muted); border-color:transparent; background:transparent; box-shadow:none; }
button.ghost:hover { background:#f2f4f7; color:var(--ink); }
button.small, .btn.small { height:28px; padding:0 10px; font-size:12.5px; }
button:disabled { opacity:.55; cursor:not-allowed; }
.filters .btn.on { border-color:var(--brand); background:var(--brand-soft); color:var(--brand-ink);
                  font-weight:600; box-shadow:none; }

/* --- Forms ------------------------------------------------------------ */
input[type=text], input[type=email], input[type=password], input[type=number],
input[type=search], select, textarea {
  font:inherit; font-size:13.5px; height:36px; padding:0 11px; border:1px solid var(--line-2);
  border-radius:8px; background:#fff; color:var(--ink); max-width:100%;
  box-shadow:0 1px 2px rgba(16,24,40,.04); transition:border-color .12s, box-shadow .12s; }
textarea { height:auto; padding:9px 11px; min-height:80px; resize:vertical; }
select { appearance:none; padding-right:32px;
  background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='12' viewBox='0 0 12 12'%3E%3Cpath d='M2.5 4.5 6 8l3.5-3.5' fill='none' stroke='%23667085' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E");
  background-repeat:no-repeat; background-position:right 11px center; }
input::placeholder, textarea::placeholder { color:#98a2b3; }
input:focus, select:focus, textarea:focus, button:focus-visible, .btn:focus-visible, a:focus-visible {
  outline:none; border-color:var(--brand); box-shadow:0 0 0 3px rgba(28,28,30,.16); }
input[type=number] { width:110px; font-variant-numeric:tabular-nums; }

.field { display:flex; flex-direction:column; gap:6px; min-width:0; }
.field > label { font-size:12.5px; font-weight:600; color:var(--ink); }
.field .hint { font-size:12px; color:var(--muted); line-height:1.4; }
.input-group { display:flex; align-items:stretch; min-width:0; }
.input-group input { border-radius:8px 0 0 8px; flex:1; min-width:0; }
.input-group .suffix { display:inline-flex; align-items:center; padding:0 11px; font-size:12px;
  color:var(--muted); background:#f9fafb; border:1px solid var(--line-2); border-left:0;
  border-radius:0 8px 8px 0; white-space:nowrap; }
.field > input, .field > select, .field > textarea, .field .input-group { width:100%; }
.form-grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(230px,1fr)); gap:16px 20px; }
.form-section { border-top:1px solid var(--line); padding-top:20px; margin-top:22px; }
.form-section:first-of-type { border-top:0; padding-top:0; margin-top:0; }
.form-section h2 { margin:0 0 4px; }
.form-section .section-hint { color:var(--muted); font-size:12.5px; margin:0 0 16px; }
.form-actions { display:flex; gap:10px; align-items:center; margin-top:24px; padding-top:18px;
                border-top:1px solid var(--line); flex-wrap:wrap; }

/* --- Toolbars / filters ----------------------------------------------- */
.filters { display:flex; gap:8px; flex-wrap:wrap; align-items:center; background:var(--card);
           border:1px solid var(--line); border-radius:var(--radius); padding:12px;
           margin-bottom:16px; box-shadow:var(--shadow); }
.filters input[type=text], .filters select { height:34px; }
.filters input[type=text] { min-width:240px; flex:1; max-width:340px; }
.actions { display:flex; gap:6px; flex-wrap:wrap; align-items:center; }
.actions form { display:inline-flex; gap:6px; align-items:center; margin:0; }
.actions input[type=number] { width:96px; height:30px; }
.actions button { height:30px; padding:0 10px; font-size:12.5px; }
.form-row { display:flex; gap:8px; align-items:center; flex-wrap:wrap; margin-top:12px; }
.form-row input[type=text] { flex:1; min-width:240px; }
.decision { display:flex; flex-direction:column; gap:8px; min-width:220px; }
.decision input[type=text] { width:100%; height:32px; }
.decision .actions button { flex:1; }

/* --- Users table ------------------------------------------------------ */
.user-cell { display:flex; align-items:center; gap:10px; }
.avatar-sm { width:34px; height:34px; border-radius:50%; background:#f2f4f7; color:var(--ink);
             display:grid; place-items:center; font-size:12px; font-weight:700; flex:none; }
.avatar-sm.admin { background:var(--bronze, #c79a4b); color:#fff; }
.block { display:block; }
.tiny { font-size:11.5px; }
.right { text-align:right; }
.nowrap { white-space:nowrap; }
.tabular { font-variant-numeric: tabular-nums; }
.filters-count { margin-left:auto; font-size:12.5px; color:var(--muted); }
.badge.warn { background:#fffaeb; color:#b54708; }
.row-menu { display:inline-block; text-align:left; }
.row-menu > summary { list-style:none; cursor:pointer; width:34px; height:34px; border-radius:8px;
  display:grid; place-items:center; color:var(--muted); font-size:20px; line-height:1;
  border:1px solid var(--line); background:#fff; }
.row-menu > summary::-webkit-details-marker { display:none; }
.row-menu > summary:hover { background:#f9fafb; color:var(--ink); }
.row-menu[open] > summary { background:var(--bg); color:var(--ink); border-color:var(--line-2); }
.row-menu-body { display:flex; flex-direction:column; gap:6px; margin-top:8px; min-width:200px; }
.row-menu-body form { display:flex; gap:6px; align-items:center; margin:0; }
.row-menu-body button { height:30px; padding:0 10px; font-size:12.5px; flex:1; justify-content:flex-start; }
.wallet-form input[type=number] { width:84px; height:30px; }
.wallet-form .rs { font-size:12px; color:var(--muted); }
.empty span { display:block; font-size:12.5px; }

/* --- Messages --------------------------------------------------------- */
.ok, .err { display:flex; align-items:flex-start; gap:8px; padding:11px 14px; border-radius:10px;
            margin-bottom:16px; font-size:13.5px; border:1px solid transparent; }
.ok { background:var(--good-bg); color:var(--good); border-color:#abefc6; }
.err { background:var(--bad-bg); color:var(--bad); border-color:#fecdca; }
.ok::before, .err::before { font-weight:700; line-height:1.4; }
.ok::before { content:'✓'; }
.err::before { content:'!'; }
.muted { color:var(--muted); font-size:13px; }
.empty { text-align:center; color:var(--muted); padding:28px 12px; }
.empty strong { display:block; color:var(--ink); font-size:14px; margin-bottom:2px; }

/* --- Login ------------------------------------------------------------ */
.login-wrap { min-height:100vh; display:flex; align-items:center; justify-content:center;
              padding:20px; background:
              radial-gradient(1000px 500px at 15% -10%, #fff1e6 0%, transparent 60%),
              radial-gradient(900px 500px at 110% 110%, #ece9ff 0%, transparent 55%), var(--bg); }
.login { width:390px; max-width:100%; background:#fff; border:1px solid var(--line);
         border-radius:16px; padding:30px; box-shadow:0 12px 32px rgba(16,24,40,.10); }
.login .mark { width:40px; height:40px; margin-bottom:16px; }
.login h1 { font-size:20px; margin:0 0 4px; font-weight:650; }
.login .sub { color:var(--muted); font-size:13px; margin:0 0 18px; }
.login label { display:block; font-size:12.5px; font-weight:600; margin:14px 0 6px; }
.login input { width:100%; }
.login button { width:100%; margin-top:20px; height:40px; }
.login .foot { margin-top:16px; font-size:12px; color:var(--muted); text-align:center; }

/* --- Responsive ------------------------------------------------------- */
@media (max-width: 900px) {
  .layout { flex-direction:column; }
  .side { width:auto; height:auto; position:static; overflow:visible; padding:8px 10px 10px; }
  .side-brand { display:none; }
  .side-nav { flex-direction:row; gap:4px; overflow-x:auto; }
  .side-group { display:contents; }
  .side-group-label { display:none; }
  .side a.nav { margin:0; border-radius:8px; padding:8px 12px; white-space:nowrap; font-size:13px; }
  .side a.nav.on { box-shadow:inset 0 -3px 0 var(--brand); background:rgba(255,138,61,.12); }
  .topbar { padding:0 16px; height:52px; }
  .top-right .who { display:none; }
  main { padding:18px 16px 40px; }
  .page-head { margin-bottom:16px; }
  .page-head h1 { font-size:21px; }
  .panel { padding:16px; }
  .table-scroll { margin:0 -16px; padding:0 16px; }
  .filters input[type=text] { min-width:0; flex:1 1 100%; max-width:none; }
}
</style>
</head>
<body>
<div class="layout">
<aside class="side">
  <a class="side-brand" href="index.php" aria-label="Safar Admin">
    <img class="brand-word" src="/brand/safar_wordmark_light.png" alt="Safar" />
  </a>
  <nav class="side-nav" aria-label="Admin sections">
    <?php foreach ($navGroups as $group => $keys): ?>
      <div class="side-group">
        <span class="side-group-label"><?= e($group) ?></span>
        <?php foreach ($keys as $key): ?>
          <a class="nav <?= $key === $page ? 'on' : '' ?>" href="<?= e($key) ?>.php"
             <?= $key === $page ? 'aria-current="page"' : '' ?>>
            <span class="ico" aria-hidden="true"><svg viewBox="0 0 24 24"><?= $icons[$key] ?? '' ?></svg></span>
            <span><?= e($nav[$key]) ?></span>
          </a>
        <?php endforeach; ?>
      </div>
    <?php endforeach; ?>
  </nav>
</aside>
<div class="content">
<header class="topbar">
  <div class="crumbs">
    <a href="index.php">Admin</a>
    <span class="sep" aria-hidden="true">/</span>
    <strong><?= e($title) ?></strong>
  </div>
  <div class="top-right">
    <span class="who"><b><?= e($admin['name']) ?></b></span>
    <a class="btn small" href="logout.php">Log out</a>
  </div>
</header>
<main>
<div class="page-head"><h1><?= e($title) ?></h1></div>
