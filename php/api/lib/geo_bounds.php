<?php
/**
 * CO-Ride serves Pakistan only. Every coordinate that can reach the map is
 * checked against this box (including AJK and Gilgit-Baltistan), so neither
 * a search result nor a spoofed tracking update can put a ride abroad.
 */
declare(strict_types=1);

const PK_LAT_MIN = 23.35;
const PK_LAT_MAX = 37.15;
const PK_LNG_MIN = 60.50;
const PK_LNG_MAX = 77.90;

function in_pakistan(float $lat, float $lng): bool
{
    return $lat >= PK_LAT_MIN && $lat <= PK_LAT_MAX
        && $lng >= PK_LNG_MIN && $lng <= PK_LNG_MAX;
}

function require_pakistan(float $lat, float $lng): void
{
    if (!in_pakistan($lat, $lng)) {
        json_error('validation', 'CO-Ride only covers locations inside Pakistan.', 422);
    }
}
