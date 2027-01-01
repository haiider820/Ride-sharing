<?php
/**
 * Admin report queue.
 *   GET  ?status=open|resolved|dismissed|all
 *   POST {id, status: resolved|dismissed|open, admin_note}
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__, 2) . '/admin/includes/audit.php';

$admin = require_admin();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $status = (string) ($_GET['status'] ?? 'open');
    $rows = $status === 'all'
        ? fetch_all('SELECT * FROM reports ORDER BY created_at DESC LIMIT 200')
        : fetch_all(
            'SELECT * FROM reports WHERE status = ? ORDER BY created_at DESC LIMIT 200',
            [$status]
        );
    json_success(array_map('report_out', $rows));
}

require_method('POST');
$body = request_body();
$id = body_id($body);
$report = fetch_one('SELECT * FROM reports WHERE id = ?', [$id]);
if ($report === null) {
    json_error('not_found', 'Report not found.', 404);
}
$status = (string) ($body['status'] ?? 'resolved');
if (!in_array($status, ['open', 'resolved', 'dismissed'], true)) {
    json_error('validation', 'Invalid status.', 422);
}
$note = sanitise_free_text((string) ($body['admin_note'] ?? ''), 500);
update_row('reports', $id, ['status' => $status, 'admin_note' => $note]);
admin_audit('report.' . $status, 'report', $id, null, (int) $admin['id']);
$report = fetch_one('SELECT * FROM reports WHERE id = ?', [$id]);
json_success(report_out($report));
