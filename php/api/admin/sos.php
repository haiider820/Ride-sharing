<?php
/**
 * Admin SOS queue.
 *   GET  ?status=all|active|acknowledged|resolved
 *   POST {id}   resolve an alert
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__, 2) . '/admin/includes/audit.php';

$admin = require_admin();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $status = (string) ($_GET['status'] ?? 'all');
    $rows = $status === 'all'
        ? fetch_all('SELECT * FROM sos_events ORDER BY created_at DESC LIMIT 200')
        : fetch_all(
            'SELECT * FROM sos_events WHERE status = ? ORDER BY created_at DESC LIMIT 200',
            [$status]
        );
    json_success(array_map('sos_out', $rows));
}

require_method('POST');
$body = request_body();
$id = body_id($body);
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id]);
if ($event === null) {
    json_error('not_found', 'Alert not found.', 404);
}
q("UPDATE sos_events SET status = 'resolved' WHERE id = ?", [$id]);
try {
    q('UPDATE sos_events SET share_expires_at = NOW() WHERE id = ?', [$id]);
} catch (Throwable) {
    // Pre-migration column; share.php rejects resolved anyway.
}
admin_audit('sos.resolve', 'sos', $id, null, (int) $admin['id']);
$event = fetch_one('SELECT * FROM sos_events WHERE id = ?', [$id]);
json_success(sos_out($event));
