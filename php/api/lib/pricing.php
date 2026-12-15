<?php
/**
 * Fare pricing: one editable rule row drives every estimate.
 *
 * The estimate is always computed server-side from the stored rule, so a
 * client can never invent or tamper with a fare. Admins edit the rule from
 * the admin app.
 */
declare(strict_types=1);

require_once __DIR__ . '/../db.php';

const PEAK_HOURS = [7, 8, 9, 17, 18, 19, 20];

const DEFAULT_RULE = [
    'base_fare' => 100.0,
    'per_km' => 35.0,
    'per_minute' => 2.0,
    'minimum_fare' => 150.0,
    'car_multiplier' => 1.0,
    'bike_multiplier' => 0.6,
    'van_multiplier' => 1.4,
    'peak_multiplier' => 1.3,
    'night_multiplier' => 1.2,
    'night_start_hour' => 22,
    'night_end_hour' => 6,
    'commission_percent' => 15.0,
];

function get_or_create_rule(): array
{
    $rule = fetch_one('SELECT * FROM fare_rules ORDER BY id LIMIT 1');
    if ($rule === null) {
        insert_row('fare_rules', DEFAULT_RULE);
        $rule = fetch_one('SELECT * FROM fare_rules ORDER BY id LIMIT 1');
    }
    return $rule;
}

function vehicle_multiplier(array $rule, string $vehicleType): float
{
    return match ($vehicleType) {
        'bike' => (float) $rule['bike_multiplier'],
        'van' => (float) $rule['van_multiplier'],
        default => (float) $rule['car_multiplier'],
    };
}

/** Night surge outside the night window, peak surge in commute hours, else 1. */
function surge_for(array $rule, ?int $timestamp = null): float
{
    $hour = (int) date('G', $timestamp ?? time());
    $night = (int) $rule['night_start_hour'];
    $end = (int) $rule['night_end_hour'];
    $isNight = $night > $end
        ? ($hour >= $night || $hour < $end)
        : ($hour >= $night && $hour < $end);
    if ($isNight) {
        return (float) $rule['night_multiplier'];
    }
    if (in_array($hour, PEAK_HOURS, true)) {
        return (float) $rule['peak_multiplier'];
    }
    return 1.0;
}

function estimate_fare(
    float $distanceKm,
    float $durationMinutes = 0,
    string $vehicleType = 'car',
    ?int $timestamp = null
): array {
    $rule = get_or_create_rule();
    $vmult = vehicle_multiplier($rule, $vehicleType);
    $surge = surge_for($rule, $timestamp);
    $raw = (
        (float) $rule['base_fare']
        + $distanceKm * (float) $rule['per_km']
        + max(0.0, $durationMinutes) * (float) $rule['per_minute']
    ) * $vmult * $surge;
    $fare = round(max($raw, (float) $rule['minimum_fare'] * $vmult), 2);

    return [
        'distance_km' => round($distanceKm, 2),
        'vehicle_type' => $vehicleType,
        'base_fare' => (float) $rule['base_fare'],
        'per_km' => (float) $rule['per_km'],
        'per_minute' => (float) $rule['per_minute'],
        'surge_multiplier' => $surge,
        'vehicle_multiplier' => $vmult,
        'estimated_fare' => $fare,
        'minimum_fare' => (float) $rule['minimum_fare'],
        'commission' => round($fare * (float) $rule['commission_percent'] / 100, 2),
        'currency' => CURRENCY,
    ];
}

/** Fare columns to merge into a ride status row, or [] when no distance. */
function fare_fields(?float $distanceKm, string $vehicleType, ?int $timestamp): array
{
    if ($distanceKm === null) {
        return [];
    }
    $fare = estimate_fare($distanceKm, 0, $vehicleType, $timestamp);
    return [
        'distance_km' => $fare['distance_km'],
        'vehicle_type' => $vehicleType,
        'estimated_fare' => $fare['estimated_fare'],
        'surge_multiplier' => $fare['surge_multiplier'],
    ];
}
