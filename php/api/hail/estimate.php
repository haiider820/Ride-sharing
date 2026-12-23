<?php
/**
 * Fare band for a route: the distance and the min/max a rider may offer or a
 * driver may bid. The app shows exactly these numbers, so the client preview
 * and the server validation can never disagree.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$originLat = (float) ($_GET['origin_lat'] ?? 0);
$originLng = (float) ($_GET['origin_lng'] ?? 0);
$destLat = (float) ($_GET['destination_lat'] ?? 0);
$destLng = (float) ($_GET['destination_lng'] ?? 0);
require_pakistan($originLat, $originLng);
require_pakistan($destLat, $destLng);

$distance = distance_km($originLat, $originLng, $destLat, $destLng);
$bounds = hail_fare_bounds($distance);
if ($bounds === null) {
    json_error('validation', 'Could not estimate this route.', 422);
}
json_success([
    'distance_km' => $distance,
    'fare_min' => $bounds['min'],
    'fare_max' => $bounds['max'],
    'fare_estimate' => $bounds['estimate'],
]);
