<?php
/**
 * Driver mode: ride-now requests near me, closest first, with my own bid
 * on each one. Requires a live online presence.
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
expire_due_hails();

$rows = fetch_all(
    "SELECT * FROM hail_requests
     WHERE status = 'searching' AND expires_at > NOW() AND rider_id <> ?
     ORDER BY created_at DESC LIMIT 100",
    [(int) $user['id']]
);

$out = [];
foreach ($rows as $row) {
    $km = null;
    if ($row['origin_lat'] !== null && $row['origin_lng'] !== null) {
        $km = distance_km(
            (float) $presence['lat'],
            (float) $presence['lng'],
            (float) $row['origin_lat'],
            (float) $row['origin_lng']
        );
        if ($km > HAIL_RADIUS_KM) {
            continue;
        }
    }
    $out[] = hail_out($row, $user, $km);
}
usort(
    $out,
    fn (array $a, array $b): int =>
        ($a['distance_km'] ?? 9999) <=> ($b['distance_km'] ?? 9999)
);
json_success(array_slice($out, 0, 30));
