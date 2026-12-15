<?php
/** Server-computed fare estimate for a distance, vehicle and time. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

require_auth();
$body = request_body();

$distance = (float) ($body['distance_km'] ?? 0);
if ($distance <= 0 || $distance > 2000) {
    json_error('validation', 'Distance must be between 0 and 2000 km.', 422);
}
$duration = max(0.0, (float) ($body['duration_minutes'] ?? 0));
$vehicle = (string) ($body['vehicle_type'] ?? 'car');
if (!in_array($vehicle, ['car', 'bike', 'van'], true)) {
    json_error('validation', 'Invalid vehicle type.', 422);
}
$at = parse_datetime(isset($body['at']) ? (string) $body['at'] : null);

json_success(estimate_fare($distance, $duration, $vehicle, $at?->getTimestamp()));
