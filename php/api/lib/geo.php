<?php
/**
 * Geo helpers: great-circle distance maths and OpenStreetMap geocoding.
 *
 * No Google Maps anywhere: search uses Nominatim (OSM), and the server
 * only does arithmetic on coordinates the app already resolved.
 */
declare(strict_types=1);

require_once dirname(__DIR__, 2) . '/config.php';

/** Great-circle distance in kilometres. */
function haversine_km(float $lat1, float $lng1, float $lat2, float $lng2): float
{
    $r = 6371.0;
    $dLat = deg2rad($lat2 - $lat1);
    $dLng = deg2rad($lng2 - $lng1);
    $a = sin($dLat / 2) ** 2
        + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;
    return $r * 2 * atan2(sqrt($a), sqrt(1 - $a));
}

/**
 * Forward geocode through Nominatim (OpenStreetMap).
 *
 * Respects the public usage policy: at most one call per second and an
 * identifying User-Agent. Returns a list of
 * {display_name, lat, lon} entries (empty on any failure).
 */
function nominatim_search(string $query, int $limit = 5): array
{
    static $lastCall = 0.0;
    $wait = 1.0 - (microtime(true) - $lastCall);
    if ($wait > 0) {
        usleep((int) ($wait * 1_000_000));
    }
    $lastCall = microtime(true);

    $url = 'https://nominatim.openstreetmap.org/search?' . http_build_query([
        'q' => $query,
        'format' => 'jsonv2',
        'limit' => $limit,
        'countrycodes' => 'pk',
    ]);
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 8,
        CURLOPT_USERAGENT => APP_USER_AGENT,
        CURLOPT_HTTPHEADER => ['Accept: application/json'],
    ]);
    $raw = curl_exec($ch);
    curl_close($ch);

    if (!is_string($raw)) {
        return [];
    }
    $data = json_decode($raw, true);
    if (!is_array($data)) {
        return [];
    }
    return array_map(fn (array $p): array => [
        'display_name' => (string) ($p['display_name'] ?? ''),
        'lat' => (float) ($p['lat'] ?? 0),
        'lon' => (float) ($p['lon'] ?? 0),
    ], array_values(array_filter($data, static function (array $p): bool {
        $lat = (float) ($p['lat'] ?? 0);
        $lon = (float) ($p['lon'] ?? 0);
        return $lat !== 0.0 && $lon !== 0.0 && in_pakistan($lat, $lon);
    })));
}

/**
 * Reverse geocode a coordinate through Nominatim (OpenStreetMap).
 *
 * Same usage policy as the forward search: one call per second and an
 * identifying User-Agent. Returns {display_name, lat, lon} or null.
 */
function nominatim_reverse(float $lat, float $lon): ?array
{
    if (!in_pakistan($lat, $lon)) {
        return null;
    }
    static $lastCall = 0.0;
    $wait = 1.0 - (microtime(true) - $lastCall);
    if ($wait > 0) {
        usleep((int) ($wait * 1_000_000));
    }
    $lastCall = microtime(true);

    $url = 'https://nominatim.openstreetmap.org/reverse?' . http_build_query([
        'lat' => $lat,
        'lon' => $lon,
        'format' => 'jsonv2',
        'zoom' => 14,
    ]);
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 8,
        CURLOPT_USERAGENT => APP_USER_AGENT,
        CURLOPT_HTTPHEADER => ['Accept: application/json'],
    ]);
    $raw = curl_exec($ch);
    curl_close($ch);

    if (!is_string($raw)) {
        return null;
    }
    $data = json_decode($raw, true);
    if (!is_array($data) || !isset($data['display_name'])) {
        return null;
    }
    return [
        'display_name' => (string) $data['display_name'],
        'lat' => (float) ($data['lat'] ?? $lat),
        'lon' => (float) ($data['lon'] ?? $lon),
    ];
}
