<?php
/**
 * Expiry job for a cron: departed statuses expire, stale pending
 * requests expire. Idempotent and safe to run often.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$requests = (int) fetch_val("SELECT COUNT(*) FROM ride_requests WHERE status = 'pending' AND expires_at < NOW()");
$statuses = (int) fetch_val(
    "SELECT COUNT(*) FROM ride_statuses
     WHERE status = 'active' AND departure_time < NOW()
        OR status IN ('matched','full') AND departure_time < DATE_SUB(NOW(), INTERVAL 24 HOUR)"
);
expire_due_requests();
expire_due_statuses();

// Breadcrumbs for ended rides are cleared with the ride; this also keeps
// abandoned/old rows from growing forever.
q('DELETE FROM ride_location_points WHERE recorded_at < DATE_SUB(NOW(), INTERVAL 6 HOUR)');

// History leaves the app after HISTORY_DAYS (the list endpoints filter it
// too). Financial and rating rows are never deleted: a ride with payments,
// reviews or SOS history stays in the database, it just stops being shown.
$old = fetch_all(
    "SELECT id FROM ride_statuses
     WHERE status IN ('completed','cancelled','expired')
       AND departure_time < DATE_SUB(NOW(), INTERVAL " . HISTORY_DAYS . " DAY)
       AND id NOT IN (SELECT ride_status_id FROM payments WHERE ride_status_id IS NOT NULL)
       AND id NOT IN (SELECT ride_status_id FROM reviews)
       AND id NOT IN (SELECT ride_status_id FROM sos_events WHERE ride_status_id IS NOT NULL)
     LIMIT 200"
);
$pruned = 0;
foreach ($old as $ride) {
    $id = (int) $ride['id'];
    $reqs = 'SELECT id FROM ride_requests WHERE ride_status_id = ' . $id;
    $chats = 'SELECT id FROM chats WHERE ride_request_id IN (' . $reqs . ')';
    q('DELETE FROM chat_messages WHERE chat_id IN (' . $chats . ')');
    q('DELETE FROM chats WHERE ride_request_id IN (' . $reqs . ')');
    q('DELETE FROM ride_requests WHERE ride_status_id = ?', [$id]);
    q('DELETE FROM ride_locations WHERE ride_status_id = ?', [$id]);
    q('DELETE FROM ride_location_points WHERE ride_status_id = ?', [$id]);
    q('DELETE FROM ride_statuses WHERE id = ?', [$id]);
    $pruned++;
}

json_success([
    'requests_expired' => $requests,
    'statuses_expired' => $statuses,
    'history_pruned' => $pruned,
]);
