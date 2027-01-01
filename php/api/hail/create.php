<?php
/** Rider asks for a ride now; nearby drivers will bid. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
require_complete_profile($user);
rate_limit('hail_create:' . $user['id'], 10, 3600);
// No global expiry sweep here: nearby/mine filter by expires_at and
// jobs/expire.php flips stored status.

$body = request_body();
$origin = sanitise_free_text((string) ($body['origin_text'] ?? ''), 150);
$destination = sanitise_free_text((string) ($body['destination_text'] ?? ''), 150);
if ($origin === '' || $destination === '') {
    json_error('validation', 'Pick a pickup point and a destination.', 422);
}
$seats = max(1, min(6, (int) ($body['seats'] ?? 1)));
$trip = (string) ($body['trip_type'] ?? 'one_way');
if (!in_array($trip, ['one_way', 'two_way'], true)) {
    json_error('validation', 'Invalid trip type.', 422);
}
$point = static function (array $body, string $latKey, string $lngKey): array {
    $lat = $body[$latKey] ?? null;
    $lng = $body[$lngKey] ?? null;
    if ($lat === null || $lng === null) {
        return [$latKey => null, $lngKey => null];
    }
    $lat = (float) $lat;
    $lng = (float) $lng;
    require_pakistan($lat, $lng);
    return [$latKey => $lat, $lngKey => $lng];
};
$points = $point($body, 'origin_lat', 'origin_lng')
    + $point($body, 'destination_lat', 'destination_lng');

$distance = null;
if (isset($points['origin_lat'], $points['origin_lng'],
    $points['destination_lat'], $points['destination_lng'])) {
    $distance = distance_km(
        (float) $points['origin_lat'],
        (float) $points['origin_lng'],
        (float) $points['destination_lat'],
        (float) $points['destination_lng']
    );
}

$fare = $body['offered_fare'] ?? null;
if ($fare !== null && $fare !== '') {
    $fare = round((float) $fare, 2);
    if ($fare <= 0 || $fare > 1_000_000) {
        json_error('validation', 'Fare must be between 1 and 1,000,000.', 422);
    }
    $bounds = hail_fare_bounds($distance);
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
} else {
    $fare = null;
}

// One live request at a time: a new one replaces the old search.
q(
    "UPDATE hail_requests SET status = 'cancelled'
     WHERE rider_id = ? AND status = 'searching'",
    [(int) $user['id']]
);
q(
    "UPDATE hail_bids b JOIN hail_requests h ON h.id = b.hail_id
     SET b.status = 'withdrawn'
     WHERE h.rider_id = ? AND h.status = 'cancelled' AND b.status = 'offered'",
    [(int) $user['id']]
);

$id = insert_row(
    'hail_requests',
    [
        'rider_id' => (int) $user['id'],
        'origin_text' => $origin,
        'destination_text' => $destination,
        'seats' => $seats,
        'offered_fare' => $fare,
        'trip_type' => $trip,
        'status' => 'searching',
        'expires_at' => date('Y-m-d H:i:s', time() + HAIL_TTL_MINUTES * 60),
    ]
    + $points
);
publish_event('public', 'hail.changed', ['hail_id' => $id]);

$hail = fetch_one('SELECT * FROM hail_requests WHERE id = ?', [$id]);
json_success(hail_out(with_joined_user($hail, $user), $user), 201);
