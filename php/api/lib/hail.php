<?php
/**
 * Ride-now (inDrive-style) helpers: driver presence and the hail/bid flow.
 */
declare(strict_types=1);

require_once __DIR__ . '/auth.php';
require_once __DIR__ . '/rides.php';
require_once __DIR__ . '/pricing.php';

const HAIL_RADIUS_KM = 25.0;
const HAIL_TTL_MINUTES = 30;
const PRESENCE_FRESH_MINUTES = 5;

// A bid may sit within this band around the distance-based estimate: below
// the low end the ride is not worth driving, above the high end it is a
// rip-off. The same band is enforced for rider offers and driver bids.
const HAIL_FARE_LOW = 0.7;
const HAIL_FARE_HIGH = 1.5;

// When a hail has no route coordinates there is no distance band to check
// against. Offers/bids are still capped far below the old Rs 1,000,000
// ceiling: Rs 50,000 covers any plausible intercity fare in Pakistan.
const HAIL_MAX_FARE_NO_ROUTE = 50000.0;

/** Only approved/verified drivers can go online or bid. */
function require_verified_driver(array $user): void
{
    if ((int) $user['is_driver_verified'] === 1
        || ($user['driver_status'] ?? 'none') === 'approved') {
        return;
    }
    json_error('forbidden', 'Only verified drivers can do this. Get verified in the Driver centre.', 403);
}

/** Great-circle distance in km. */
function distance_km(float $lat1, float $lng1, float $lat2, float $lng2): float
{
    $earth = 6371.0;
    $dLat = deg2rad($lat2 - $lat1);
    $dLng = deg2rad($lng2 - $lng1);
    $a = sin($dLat / 2) ** 2
        + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;
    return round($earth * 2 * atan2(sqrt($a), sqrt(1 - $a)), 2);
}

/** Distance of a hail route, when both ends were picked. */
function hail_distance(array $hail): ?float
{
    if ($hail['origin_lat'] === null || $hail['origin_lng'] === null
        || $hail['destination_lat'] === null || $hail['destination_lng'] === null) {
        return null;
    }
    return distance_km(
        (float) $hail['origin_lat'],
        (float) $hail['origin_lng'],
        (float) $hail['destination_lat'],
        (float) $hail['destination_lng']
    );
}

/**
 * Allowed fare band for a distance: the pricing estimate, with a floor and a
 * ceiling. Null when the distance is unknown (no map points picked).
 *
 * @return array{min:float,max:float,estimate:float}|null
 */
function hail_fare_bounds(?float $distanceKm, string $vehicleType = 'car'): ?array
{
    if ($distanceKm === null || $distanceKm <= 0) {
        return null;
    }
    $fare = estimate_fare($distanceKm, 0, $vehicleType, null);
    $estimate = (float) $fare['estimated_fare'];
    $min = max((float) ($fare['minimum_fare'] ?? 0), round($estimate * HAIL_FARE_LOW, 2));
    $max = round($estimate * HAIL_FARE_HIGH, 2);
    if ($max < $min) {
        $max = $min;
    }
    return ['min' => $min, 'max' => $max, 'estimate' => $estimate];
}

/**
 * Bounding box around a point, as [latMin, latMax, lngMin, lngMax].
 * A lat/lng BETWEEN prefilter on an indexed column pair narrows the
 * scan to the neighbourhood; the exact haversine check then runs only
 * on those rows. Divisors are deliberately conservative (box slightly
 * larger than the circle) so no in-radius row is ever excluded.
 *
 * @return array{0:float,1:float,2:float,3:float}
 */
function geo_bbox(float $lat, float $lng, float $radiusKm): array
{
    $latDelta = $radiusKm / 110.0;
    $lngDelta = $radiusKm / (111.32 * max(0.2, cos(deg2rad($lat))));
    return [
        $lat - $latDelta,
        $lat + $latDelta,
        $lng - $lngDelta,
        $lng + $lngDelta,
    ];
}

/**
 * SQL haversine distance (km) from a bound point to a row's coordinates.
 * Column names are code constants at every call site, never input.
 * Bind order for the three placeholders: point lat, point lat, point lng.
 */
function haversine_sql(string $latColumn, string $lngColumn): string
{
    return "(6371 * 2 * ASIN(LEAST(1, SQRT("
        . "POWER(SIN(RADIANS($latColumn - ?) / 2), 2)"
        . " + COS(RADIANS(?)) * COS(RADIANS($latColumn))"
        . " * POWER(SIN(RADIANS($lngColumn - ?) / 2), 2)))))";
}

function expire_due_hails(): void
{
    q("UPDATE hail_requests SET status = 'expired'
       WHERE status = 'searching' AND expires_at < NOW()");
}

/** An online driver is only "available" while their app keeps presence fresh. */
function presence_is_live(array $row): bool
{
    return (int) $row['is_online'] === 1
        && strtotime((string) $row['updated_at']) > time() - PRESENCE_FRESH_MINUTES * 60;
}

function presence_out(array $row, ?array $viewer = null): array
{
    // List endpoints JOIN the driver in as pu_ columns; only fetch when
    // the caller handed us a bare presence row.
    $user = joined_user($row)
        ?? fetch_one('SELECT * FROM users WHERE id = ?', [(int) $row['user_id']]);
    return [
        'driver' => $user !== null ? public_user($user, $viewer) : null,
        'lat' => (float) $row['lat'],
        'lng' => (float) $row['lng'],
        'vehicle_type' => $row['vehicle_type'],
        'seats_available' => (int) $row['seats_available'],
        'online' => presence_is_live($row),
        'updated_at' => $row['updated_at'],
    ];
}

function bid_out(array $bid, ?array $viewer = null): array
{
    $driver = joined_user($bid)
        ?? fetch_one('SELECT * FROM users WHERE id = ?', [(int) $bid['driver_id']]);
    return [
        'id' => (string) $bid['id'],
        'hail_id' => (string) $bid['hail_id'],
        'driver' => $driver !== null ? public_user($driver, $viewer) : null,
        'fare' => $bid['fare'] !== null ? (float) $bid['fare'] : null,
        'message' => $bid['message'] ?? '',
        'status' => $bid['status'],
        'created_at' => $bid['created_at'],
    ];
}

/**
 * JSON shape of a hail request. Bids are included for the rider (all of
 * them) and for a driver (only their own).
 *
 * $distance is the ROUTE distance (pickup to dropoff) driving distance_km
 * and the fare band; it is computed from the hail coordinates when not
 * given. $driverDistanceKm (driver to pickup, nearby list only) is
 * reported separately as driver_distance_km and never feeds the band.
 * $preloadedBids lets a list endpoint batch-load every viewer's own bid
 * in one query instead of one bids query per hail.
 *
 * @param array<int,array>|null $preloadedBids
 */
function hail_out(
    array $hail,
    ?array $viewer = null,
    ?float $distance = null,
    ?array $preloadedBids = null,
    ?float $driverDistanceKm = null
): array {
    $rider = joined_user($hail)
        ?? fetch_one('SELECT * FROM users WHERE id = ?', [(int) $hail['rider_id']]);
    $viewerId = $viewer !== null ? (int) $viewer['id'] : 0;
    $isRider = $viewerId === (int) $hail['rider_id'];

    $bids = $preloadedBids ?? fetch_all(
        $isRider
            ? 'SELECT b.*, ' . joined_user_select('u') . '
               FROM hail_bids b JOIN users u ON u.id = b.driver_id
               WHERE b.hail_id = ?
               ORDER BY (b.fare IS NULL), b.fare ASC, b.created_at ASC'
            : 'SELECT b.*, ' . joined_user_select('u') . '
               FROM hail_bids b JOIN users u ON u.id = b.driver_id
               WHERE b.hail_id = ? AND b.driver_id = ?',
        $isRider ? [(int) $hail['id']] : [(int) $hail['id'], $viewerId]
    );

    $out = [
        'id' => (string) $hail['id'],
        'rider' => $rider !== null ? public_user($rider, $viewer) : null,
        'origin_text' => $hail['origin_text'],
        'destination_text' => $hail['destination_text'],
        'seats' => (int) $hail['seats'],
        'offered_fare' => $hail['offered_fare'] !== null ? (float) $hail['offered_fare'] : null,
        'trip_type' => $hail['trip_type'],
        // Past-TTL searches read as expired before the job sweeps them,
        // so read paths need no expiry UPDATE.
        'status' => $hail['status'] === 'searching'
            && strtotime((string) $hail['expires_at']) <= time()
            ? 'expired'
            : $hail['status'],
        'created_at' => $hail['created_at'],
        'expires_at' => $hail['expires_at'],
        'bids' => array_map(fn (array $b): array => bid_out($b, $viewer), $bids),
    ];
    if ($driverDistanceKm !== null) {
        $out['driver_distance_km'] = round($driverDistanceKm, 2);
    }
    // Route distance and the allowed fare band are public: both sides
    // need them to negotiate inside the same limits.
    $distance ??= hail_distance($hail);
    if ($distance !== null) {
        $out['distance_km'] = $distance;
        $bounds = hail_fare_bounds($distance);
        if ($bounds !== null) {
            $out['fare_min'] = $bounds['min'];
            $out['fare_max'] = $bounds['max'];
            $out['fare_estimate'] = $bounds['estimate'];
        }
    }
    // Coordinates: exact for the rider and the matched driver, rounded to
    // ~1 km for other viewers (the map preview needs a point, the exact
    // pickup stays private until a bid is accepted).
    $matched = $hail['driver_id'] !== null && (int) $hail['driver_id'] === $viewerId;
    $showExact = $isRider || $matched;
    $coarse = static fn ($v) => $v !== null ? round((float) $v, 2) : null;
    $out['origin_lat'] = $showExact && $hail['origin_lat'] !== null
        ? (float) $hail['origin_lat'] : $coarse($hail['origin_lat']);
    $out['origin_lng'] = $showExact && $hail['origin_lng'] !== null
        ? (float) $hail['origin_lng'] : $coarse($hail['origin_lng']);
    $out['destination_lat'] = $showExact && $hail['destination_lat'] !== null
        ? (float) $hail['destination_lat'] : $coarse($hail['destination_lat']);
    $out['destination_lng'] = $showExact && $hail['destination_lng'] !== null
        ? (float) $hail['destination_lng'] : $coarse($hail['destination_lng']);
    if ($showExact) {
        $out['accepted_fare'] = $hail['accepted_fare'] !== null ? (float) $hail['accepted_fare'] : null;
        $out['ride_status_id'] = $hail['ride_status_id'] !== null ? (string) $hail['ride_status_id'] : null;
    }
    return $out;
}
