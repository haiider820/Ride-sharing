<?php
/**
 * Place search through OpenStreetMap's Nominatim (no Google Maps).
 * Respects the public usage policy via the shared throttle in geo.php.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/geo.php';

require_method('GET');

$user = require_auth();
$query = trim((string) ($_GET['q'] ?? ''));
if (mb_strlen($query) < 2 || mb_strlen($query) > 120) {
    json_error('validation', 'Enter 2-120 characters to search.', 422);
}
rate_limit('geo_search:' . $user['id'], 20, 3600);

json_success(nominatim_search($query, 5));
