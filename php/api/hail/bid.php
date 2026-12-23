<?php
/** Driver bids on a ride-now request (or improves an existing bid). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
require_verified_driver($user);
rate_limit('hail_bid:' . $user['id'], 120, 3600);

$body = request_body();
$hailId = body_id($body, 'hail_id');
$hail = fetch_one('SELECT * FROM hail_requests WHERE id = ?', [$hailId]);
if ($hail === null) {
    json_error('not_found', 'Request not found.', 404);
}
if ((int) $hail['rider_id'] === (int) $user['id']) {
    json_error('validation', 'You cannot bid on your own request.', 400);
}
if ($hail['status'] !== 'searching' || strtotime((string) $hail['expires_at']) < time()) {
    json_error('closed', 'This request is no longer open.', 400);
}
$fare = $body['fare'] ?? null;
if ($fare !== null && $fare !== '') {
    $fare = round((float) $fare, 2);
    if ($fare <= 0 || $fare > 1_000_000) {
        json_error('validation', 'Fare must be between 1 and 1,000,000.', 422);
    }
} else {
    $fare = null;
}
$message = sanitise_free_text((string) ($body['message'] ?? ''), 200);

$bounds = hail_fare_bounds(hail_distance($hail));
if ($fare !== null && $bounds !== null
    && ($fare < $bounds['min'] || $fare > $bounds['max'])) {
    json_error(
        'validation',
        'Bid must be between Rs ' . round($bounds['min'])
        . ' and Rs ' . round($bounds['max']) . ' for this distance.',
        422
    );
}

$existing = fetch_one(
    'SELECT * FROM hail_bids WHERE hail_id = ? AND driver_id = ?',
    [$hailId, (int) $user['id']]
);
if ($existing !== null) {
    update_row('hail_bids', (int) $existing['id'], [
        'fare' => $fare,
        'message' => $message,
        'status' => 'offered',
    ]);
    $bidId = (int) $existing['id'];
} else {
    $bidId = insert_row('hail_bids', [
        'hail_id' => $hailId,
        'driver_id' => (int) $user['id'],
        'fare' => $fare,
        'message' => $message,
        'status' => 'offered',
    ]);
}
// The rider's phone hears it immediately; polling is the fallback.
publish_event(
    'user:' . (int) $hail['rider_id'],
    'hail.bid',
    ['hail_id' => (int) $hailId],
    [(int) $hail['rider_id']]
);

$bid = fetch_one('SELECT * FROM hail_bids WHERE id = ?', [$bidId]);
json_success(bid_out($bid, $user), 201);
