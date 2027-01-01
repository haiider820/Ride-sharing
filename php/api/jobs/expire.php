<?php
/**
 * Expiry/prune job for a cron: departed statuses, stale pending
 * requests and stale hails expire; old breadcrumbs, rate-limit rows,
 * expired refresh tokens and app history are pruned.
 * Idempotent and safe to run often.
 *
 * Locked down: CLI runs are allowed as-is (cron: php api/jobs/expire.php).
 * HTTP runs must POST with the shared secret in the X-Jobs-Secret header
 * (config constant JOBS_SECRET, or the JOBS_SECRET environment variable).
 * With no secret configured, HTTP is refused - fail closed.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

if (PHP_SAPI !== 'cli') {
    require_method('POST');
    $secret = defined('JOBS_SECRET') ? (string) JOBS_SECRET : (string) (getenv('JOBS_SECRET') ?: '');
    $given = (string) ($_SERVER['HTTP_X_JOBS_SECRET'] ?? '');
    if ($secret === '' || $given === '' || !hash_equals($secret, $given)) {
        json_error('forbidden', 'Jobs secret required.', 403);
    }
}

$requests = (int) fetch_val("SELECT COUNT(*) FROM ride_requests WHERE status = 'pending' AND expires_at < NOW()");
$statuses = (int) fetch_val(
    "SELECT COUNT(*) FROM ride_statuses
     WHERE (status = 'active' AND departure_time < NOW())
        OR (status IN ('matched','full') AND departure_time < DATE_SUB(NOW(), INTERVAL 24 HOUR))"
);
$hails = (int) fetch_val("SELECT COUNT(*) FROM hail_requests WHERE status = 'searching' AND expires_at < NOW()");
expire_due_requests();
expire_due_statuses();
expire_due_hails();

// Breadcrumbs for ended rides are cleared with the ride; this also keeps
// abandoned/old rows from growing forever.
q('DELETE FROM ride_location_points WHERE recorded_at < DATE_SUB(NOW(), INTERVAL 6 HOUR)');

// Rate-limit windows are at most a day; two-day-old rows are dead weight
// (and their keys can carry emails/IPs). Expired refresh tokens likewise.
q('DELETE FROM rate_limits WHERE window_start < DATE_SUB(NOW(), INTERVAL 2 DAY)');
q('DELETE FROM refresh_tokens WHERE expires_at < NOW()');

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
if ($old !== []) {
    // One batched delete per table for the whole page of rides, instead
    // of six deletes per ride. Ids are int-cast, never raw input.
    $ids = implode(',', array_map(fn (array $r): int => (int) $r['id'], $old));
    $reqs = "SELECT id FROM ride_requests WHERE ride_status_id IN ($ids)";
    q("DELETE FROM chat_messages WHERE chat_id IN (SELECT id FROM chats WHERE ride_request_id IN ($reqs))");
    q("DELETE FROM chats WHERE ride_request_id IN ($reqs)");
    q("DELETE FROM ride_requests WHERE ride_status_id IN ($ids)");
    q("DELETE FROM ride_locations WHERE ride_status_id IN ($ids)");
    q("DELETE FROM ride_location_points WHERE ride_status_id IN ($ids)");
    q("DELETE FROM ride_statuses WHERE id IN ($ids)");
    $pruned = count($old);
}

json_success([
    'requests_expired' => $requests,
    'statuses_expired' => $statuses,
    'hails_expired' => $hails,
    'history_pruned' => $pruned,
]);
