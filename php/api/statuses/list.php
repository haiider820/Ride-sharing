<?php
/** The feed: open statuses, soonest first, with optional filters. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
expire_due_statuses();

$where = [
    // Only rides with a free seat: a full ride leaves the plaza, and comes
    // back the moment a companion leaves (cancel.php reopens it).
    "status IN ('active', 'matched')",
    'companions_accepted < companion_limit',
    'departure_time >= NOW()',
    // Blocked pairs never see each other's statuses.
    'user_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)',
    'user_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)',
];
$params = [(int) $user['id'], (int) $user['id']];

if (($q = trim((string) ($_GET['destination'] ?? ''))) !== '') {
    $where[] = 'destination_text LIKE ?';
    $params[] = '%' . $q . '%';
}
if (($q = trim((string) ($_GET['origin'] ?? ''))) !== '') {
    $where[] = 'origin_text LIKE ?';
    $params[] = '%' . $q . '%';
}
$from = parse_datetime($_GET['date_from'] ?? null);
if ($from !== null) {
    $where[] = 'departure_time >= ?';
    $params[] = $from->format('Y-m-d H:i:s');
}
$to = parse_datetime($_GET['date_to'] ?? null);
if ($to !== null) {
    $where[] = 'departure_time <= ?';
    $params[] = $to->format('Y-m-d H:i:s');
}
if (($_GET['package_ok_only'] ?? '') === 'true') {
    $where[] = 'accepts_package = 1';
}

$rows = fetch_all(
    'SELECT * FROM ride_statuses WHERE ' . implode(' AND ', $where)
    . ' ORDER BY departure_time ASC LIMIT 100',
    $params
);

$out = [];
foreach ($rows as $row) {
    $poster = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $row['user_id']]);
    $out[] = ride_status_out($row, $poster, $user);
}
json_success($out);
