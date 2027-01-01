<?php
/**
 * Admin audit log: one row per admin action (web console and admin API
 * alike), so "actions are logged" on the login page is finally true.
 *
 * Best-effort by design: a missing admin_audit_log table (migration not
 * applied yet) must never break the action being audited.
 */
declare(strict_types=1);

require_once dirname(__DIR__, 2) . '/api/db.php';

function admin_audit(
    string $action,
    ?string $targetType = null,
    mixed $targetId = null,
    ?string $details = null,
    ?int $adminId = null
): void {
    try {
        if ($adminId === null && isset($_SESSION['admin_id'])) {
            $adminId = (int) $_SESSION['admin_id'];
        }
        insert_row('admin_audit_log', [
            'admin_id' => $adminId,
            'action' => mb_substr($action, 0, 80),
            'target_type' => $targetType !== null ? mb_substr($targetType, 0, 40) : null,
            'target_id' => $targetId !== null ? mb_substr((string) $targetId, 0, 40) : null,
            'details' => $details !== null ? mb_substr($details, 0, 500) : null,
            'ip' => mb_substr((string) ($_SERVER['REMOTE_ADDR'] ?? 'cli'), 0, 45),
        ]);
    } catch (Throwable $e) {
        error_log('admin_audit failed: ' . $e->getMessage());
    }
}
