<?php
/**
 * Reverse geocode a coordinate through OpenStreetMap's Nominatim
 * (no Google Maps). Used when the app captures the current GPS position.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/geo.php';

require_method('GET');

$user = require_auth();
$lat = filter_var($_GET['lat'] ?? null, FILTER_VALIDATE_FLOAT);
$lon = filter_var($_GET['lon'] ?? null, FILTER_VALIDATE_FLOAT);
if ($lat === false || $lon === false
    || $lat < -90 || $lat > 90 || $lon < -180 || $lon > 180) {
    json_error('validation', 'Valid lat and lon are required.', 422);
}
rate_limit('geo_reverse:' . $user['id'], 20, 3600);

json_success(nominatim_reverse((float) $lat, (float) $lon));
