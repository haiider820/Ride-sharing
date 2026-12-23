<?php
/** Online drivers near a point, closest first (for the rider's search). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$lat = (float) ($_GET['lat'] ?? 0);
$lng = (float) ($_GET['lng'] ?? 0);
require_pakistan($lat, $lng);

$rows = fetch_all(
    'SELECT * FROM driver_presence WHERE is_online = 1
       AND updated_at > DATE_SUB(NOW(), INTERVAL ? MINUTE)
       AND user_id <> ? LIMIT 200',
    [PRESENCE_FRESH_MINUTES, (int) $user['id']]
);

$near = [];
foreach ($rows as $row) {
    $km = distance_km($lat, $lng, (float) $row['lat'], (float) $row['lng']);
    if ($km <= HAIL_RADIUS_KM) {
        $near[] = ['row' => $row, 'km' => $km];
    }
}
usort($near, fn (array $a, array $b): int => $a['km'] <=> $b['km']);

$out = [];
foreach (array_slice($near, 0, 20) as $item) {
    $entry = presence_out($item['row'], $user);
    $entry['distance_km'] = $item['km'];
    $out[] = $entry;
}
json_success($out);
