<?php
/**
 * Online drivers near a point, closest first (for the rider's search).
 *
 * Geo query, not a nationwide scan: a bounding-box prefilter on the
 * (is_online, lat, lng) index narrows to the neighbourhood, then SQL
 * haversine filters to the radius, orders closest first and LIMITs.
 * The driver profile is JOINed in, so the whole page is one query.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$lat = (float) ($_GET['lat'] ?? 0);
$lng = (float) ($_GET['lng'] ?? 0);
require_pakistan($lat, $lng);

[$latMin, $latMax, $lngMin, $lngMax] = geo_bbox($lat, $lng, HAIL_RADIUS_KM);
$dist = haversine_sql('p.lat', 'p.lng');
$rows = fetch_all(
    'SELECT p.*, ' . joined_user_select('u') . ", $dist AS distance_km
     FROM driver_presence p JOIN users u ON u.id = p.user_id
     WHERE p.is_online = 1
       AND p.updated_at > DATE_SUB(NOW(), INTERVAL ? MINUTE)
       AND p.user_id <> ?
       AND p.lat BETWEEN ? AND ?
       AND p.lng BETWEEN ? AND ?
       AND $dist <= ?
     ORDER BY distance_km ASC LIMIT 20",
    [
        $lat, $lat, $lng,
        PRESENCE_FRESH_MINUTES, (int) $user['id'],
        $latMin, $latMax, $lngMin, $lngMax,
        $lat, $lat, $lng, HAIL_RADIUS_KM,
    ]
);

json_success(array_map(static function (array $row) use ($user): array {
    $entry = presence_out($row, $user);
    $entry['distance_km'] = round((float) $row['distance_km'], 2);
    return $entry;
}, $rows));
