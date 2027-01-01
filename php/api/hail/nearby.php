<?php
/**
 * Driver mode: ride-now requests near me, closest first, with my own bid
 * on each one. Requires a live online presence.
 *
 * Geo query, not a nationwide scan: bounding-box prefilter on the
 * pickup coordinates, SQL haversine for the radius and ordering, and a
 * LIMIT in SQL. Only hails WITH pickup coordinates can match (a hail
 * without them is not shown to every driver in the country), only ones
 * this driver could actually take (enough seats, not a blocked pair).
 *
 * distance_km/fare band in each entry describe the rider's ROUTE;
 * driver_distance_km is this driver's distance to the pickup.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
require_verified_driver($user);
$presence = fetch_one('SELECT * FROM driver_presence WHERE user_id = ?', [(int) $user['id']]);
if ($presence === null || !presence_is_live($presence)) {
    json_error('offline', 'Turn on driver mode first.', 403);
}

$lat = (float) $presence['lat'];
$lng = (float) $presence['lng'];
[$latMin, $latMax, $lngMin, $lngMax] = geo_bbox($lat, $lng, HAIL_RADIUS_KM);
$dist = haversine_sql('h.origin_lat', 'h.origin_lng');
$me = (int) $user['id'];
$rows = fetch_all(
    'SELECT h.*, ' . joined_user_select('u') . ", $dist AS driver_distance_km
     FROM hail_requests h JOIN users u ON u.id = h.rider_id
     WHERE h.status = 'searching' AND h.expires_at > NOW() AND h.rider_id <> ?
       AND h.origin_lat IS NOT NULL AND h.origin_lng IS NOT NULL
       AND h.origin_lat BETWEEN ? AND ?
       AND h.origin_lng BETWEEN ? AND ?
       AND h.seats <= ?
       AND h.rider_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)
       AND h.rider_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)
       AND $dist <= ?
     ORDER BY driver_distance_km ASC LIMIT 30",
    [
        $lat, $lat, $lng,
        $me, $latMin, $latMax, $lngMin, $lngMax,
        max(1, (int) $presence['seats_available']), $me, $me,
        $lat, $lat, $lng, HAIL_RADIUS_KM,
    ]
);

// My own bid on each listed hail, batch-loaded in one query.
$ownBids = [];
if ($rows !== []) {
    $ids = array_map(fn (array $r): int => (int) $r['id'], $rows);
    foreach (fetch_all(
        'SELECT b.*, ' . joined_user_select('u') . '
         FROM hail_bids b JOIN users u ON u.id = b.driver_id
         WHERE b.driver_id = ? AND b.hail_id IN ('
        . implode(',', array_fill(0, count($ids), '?')) . ')',
        array_merge([$me], $ids)
    ) as $bid) {
        $ownBids[(int) $bid['hail_id']][] = $bid;
    }
}

json_success(array_map(
    fn (array $row): array => hail_out(
        $row,
        $user,
        null,
        $ownBids[(int) $row['id']] ?? [],
        (float) $row['driver_distance_km']
    ),
    $rows
));
