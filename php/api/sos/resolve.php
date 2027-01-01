<?php
/** Resolve an SOS alert (its owner, or an admin). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/notify.php';

require_method('POST');

$user = require_auth();
$id = query_id();
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id]);
if ($event === null) {
    json_error('not_found', 'Alert not found.', 404);
}
if ((int) $event['user_id'] !== (int) $user['id'] && $user['role'] !== 'admin') {
    json_error('forbidden', 'Not your alert.', 403);
}
q("UPDATE sos_events SET status = 'resolved' WHERE id = ?", [$id]);
try {
    // Revoke the public share link immediately, not at its 24h expiry.
    q('UPDATE sos_events SET share_expires_at = NOW() WHERE id = ?', [$id]);
} catch (Throwable) {
    // Pre-migration: share.php rejects resolved alerts anyway.
}
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id]);
notify_sos_resolved(
    $event,
    sos_co_rider_ids(
        $event['ride_status_id'] !== null ? (int) $event['ride_status_id'] : null,
        (int) $event['user_id']
    )
);
json_success(sos_out($event));
