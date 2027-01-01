<?php
/**
 * Rider negotiation: change the offered fare while the request is still
 * searching. Drivers see the new number on their next refresh and can
 * improve their bid.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$id = query_id();
$body = request_body();

$hail = fetch_one('SELECT * FROM hail_requests WHERE id = ?', [$id]);
if ($hail === null) {
    json_error('not_found', 'Request not found.', 404);
}
if ((int) $hail['rider_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your request.', 403);
}
if ($hail['status'] !== 'searching'
    || strtotime((string) $hail['expires_at']) <= time()) {
    json_error('validation', 'This request is no longer searching.', 400);
}

$fare = $body['offered_fare'] ?? null;
if ($fare === null || $fare === '') {
    json_error('validation', 'Enter your fare.', 422);
}
$fare = round((float) $fare, 2);
if ($fare <= 0 || $fare > 1_000_000) {
    json_error('validation', 'Fare must be between 1 and 1,000,000.', 422);
}
$bounds = hail_fare_bounds(hail_distance($hail));
if ($bounds !== null && ($fare < $bounds['min'] || $fare > $bounds['max'])) {
    json_error(
        'validation',
        'Fare must be between Rs ' . round($bounds['min'])
        . ' and Rs ' . round($bounds['max']) . ' for this distance.',
        422
    );
}
if ($bounds === null && $fare > HAIL_MAX_FARE_NO_ROUTE) {
    json_error(
        'validation',
        'Fare must be at most Rs ' . number_format(HAIL_MAX_FARE_NO_ROUTE, 0)
        . ' without a route distance.',
        422
    );
}

$updated = q(
    "UPDATE hail_requests SET offered_fare = ?
     WHERE id = ? AND status = 'searching' AND expires_at > NOW()",
    [$fare, $id]
);
if ($updated->rowCount() !== 1) {
    json_error('validation', 'This request is no longer searching.', 400);
}
// Drivers nearby refresh; a realtime nudge makes it instant.
publish_event('public', 'hail.changed', ['hail_id' => (int) $id]);

$hail = fetch_one('SELECT * FROM hail_requests WHERE id = ?', [$id]);
json_success(hail_out(with_joined_user($hail, $user), $user));
