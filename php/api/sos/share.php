<?php
/**
 * Public trip progress for a shared SOS link. No auth: a family member
 * opens the link and sees the route and last known position only.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$token = trim((string) ($_GET['token'] ?? ''));
if ($token === '' || strlen($token) > 64) {
    json_error('validation', 'A share token is required.', 422);
}
$event = fetch_one('SELECT * FROM sos_events WHERE share_token = ?', [$token]);
if ($event === null) {
    json_error('not_found', 'Share link not found.', 404);
}
$owner = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $event['user_id']]);
$ride = $event['ride_status_id'] !== null
    ? fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [(int) $event['ride_status_id']])
    : null;
json_success(trip_share_out($event, $owner, $ride));
