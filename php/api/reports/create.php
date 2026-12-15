<?php
/** Report a user; optionally block them in the same call. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$reportedId = body_id($body, 'reported_user_id');
$rideId = isset($body['ride_status_id']) && $body['ride_status_id'] !== null && $body['ride_status_id'] !== ''
    ? body_id($body, 'ride_status_id')
    : null;
$reason = (string) ($body['reason'] ?? 'other');
$details = sanitise_free_text((string) ($body['details'] ?? ''), 500);

$reasons = ['harassment', 'noShow', 'unsafeBehaviour', 'spam', 'fakeProfile', 'other'];
if (!in_array($reason, $reasons, true)) {
    json_error('validation', 'Invalid report reason.', 422);
}
if ($reportedId === (int) $user['id']) {
    json_error('validation', 'You cannot report yourself.', 400);
}
if (fetch_one('SELECT id FROM users WHERE id = ?', [$reportedId]) === null) {
    json_error('not_found', 'User not found.', 404);
}

$id = insert_row('reports', [
    'reporter_id' => (int) $user['id'],
    'reported_user_id' => $reportedId,
    'ride_status_id' => $rideId,
    'reason' => $reason,
    'details' => $details,
]);
if (!empty($body['block'])) {
    $existing = fetch_one(
        'SELECT id FROM blocks WHERE blocker_id = ? AND blocked_id = ?',
        [(int) $user['id'], $reportedId]
    );
    if ($existing === null) {
        insert_row('blocks', [
            'blocker_id' => (int) $user['id'],
            'blocked_id' => $reportedId,
        ]);
    }
}
$report = fetch_one('SELECT * FROM reports WHERE id = ?', [$id]);
json_success(report_out($report), 201);
