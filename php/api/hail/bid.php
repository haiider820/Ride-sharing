<?php
/**
 * Driver bids on a ride-now request (or improves an existing bid).
 *
 * A bid is a matching decision, so it is checked like one: the driver
 * must be live-online (fresh presence), within HAIL_RADIUS_KM of the
 * pickup, have enough seats for the hail, and not be in a blocked pair
 * with the rider. The fare must sit in the route-distance band; with no
 * route coordinates a generous absolute cap applies instead.
 * (Hails carry no gender preference column, so there is none to enforce
 * here - see the migration/report notes.)
 */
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
if ($hail['origin_lat'] === null || $hail['origin_lng'] === null) {
    json_error('validation', 'This request has no pickup location to match against.', 422);
}

$presence = fetch_one('SELECT * FROM driver_presence WHERE user_id = ?', [(int) $user['id']]);
if ($presence === null || !presence_is_live($presence)) {
    json_error('offline', 'Turn on driver mode first.', 403);
}
if ((int) $presence['seats_available'] < (int) $hail['seats']) {
    json_error('validation', 'This request needs more seats than you have available.', 422);
}
$pickupKm = distance_km(
    (float) $presence['lat'],
    (float) $presence['lng'],
    (float) $hail['origin_lat'],
    (float) $hail['origin_lng']
);
if ($pickupKm > HAIL_RADIUS_KM) {
    json_error('validation', 'This pickup is outside your ride-now radius.', 422);
}
if (blocked_pair_exists((int) $user['id'], (int) $hail['rider_id'])) {
    json_error('forbidden', 'You cannot bid on this request.', 403);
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
if ($fare !== null && $bounds === null && $fare > HAIL_MAX_FARE_NO_ROUTE) {
    json_error(
        'validation',
        'Bid must be at most Rs ' . number_format(HAIL_MAX_FARE_NO_ROUTE, 0)
        . ' without a route distance.',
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
    $bid = array_merge($existing, [
        'fare' => $fare,
        'message' => $message,
        'status' => 'offered',
    ]);
} else {
    $bidId = insert_row('hail_bids', [
        'hail_id' => $hailId,
        'driver_id' => (int) $user['id'],
        'fare' => $fare,
        'message' => $message,
        'status' => 'offered',
    ]);
    $bid = [
        'id' => $bidId,
        'hail_id' => $hailId,
        'driver_id' => (int) $user['id'],
        'fare' => $fare,
        'message' => $message,
        'status' => 'offered',
        'created_at' => date('Y-m-d H:i:s'),
    ];
}
// The rider's phone hears it immediately; polling is the fallback.
publish_event(
    'user:' . (int) $hail['rider_id'],
    'hail.bid',
    ['hail_id' => (int) $hailId],
    [(int) $hail['rider_id']]
);

json_success(bid_out(with_joined_user($bid, $user), $user), 201);
