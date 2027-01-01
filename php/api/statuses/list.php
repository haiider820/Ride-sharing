<?php
/**
 * The feed: open statuses, soonest first, with optional filters.
 *
 * One query total: the poster is JOINed in (pu_ columns), and there is
 * no expiry UPDATE on this read path - the departure_time filter hides
 * departed rides, and jobs/expire.php flips their stored status.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();

$where = [
    // Only rides with a free seat: a full ride leaves the plaza, and comes
    // back the moment a companion leaves (cancel.php reopens it).
    "s.status IN ('active', 'matched')",
    's.companions_accepted < s.companion_limit',
    's.departure_time >= NOW()',
    // Blocked pairs never see each other's statuses.
    's.user_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)',
    's.user_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)',
];
$params = [(int) $user['id'], (int) $user['id']];

if (($q = trim((string) ($_GET['destination'] ?? ''))) !== '') {
    $where[] = 's.destination_text LIKE ?';
    $params[] = '%' . $q . '%';
}
if (($q = trim((string) ($_GET['origin'] ?? ''))) !== '') {
    $where[] = 's.origin_text LIKE ?';
    $params[] = '%' . $q . '%';
}
$from = parse_datetime($_GET['date_from'] ?? null);
if ($from !== null) {
    $where[] = 's.departure_time >= ?';
    $params[] = $from->format('Y-m-d H:i:s');
}
$to = parse_datetime($_GET['date_to'] ?? null);
if ($to !== null) {
    $where[] = 's.departure_time <= ?';
    $params[] = $to->format('Y-m-d H:i:s');
}
if (($_GET['package_ok_only'] ?? '') === 'true') {
    $where[] = 's.accepts_package = 1';
}

$rows = fetch_all(
    'SELECT s.*, ' . joined_user_select('u') . '
     FROM ride_statuses s JOIN users u ON u.id = s.user_id
     WHERE ' . implode(' AND ', $where)
    . ' ORDER BY s.departure_time ASC LIMIT 100',
    $params
);

json_success(array_map(
    fn (array $row): array => ride_status_out($row, joined_user($row), $user),
    $rows
));
