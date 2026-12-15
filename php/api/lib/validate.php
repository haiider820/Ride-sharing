<?php
/** Input validation and sanitisation, matching the app's own rules. */
declare(strict_types=1);

function normalise_email(string $raw): string
{
    return strtolower(trim($raw));
}

function is_valid_email(string $raw): bool
{
    $value = normalise_email($raw);
    $len = strlen($value);
    return $len >= 5 && $len <= 200
        && preg_match('/^[^@\s]+@[^@\s]+\.[^@\s]+$/', $value) === 1;
}

function is_valid_password(string $password): bool
{
    $len = strlen($password);
    return $len >= 8 && $len <= 128;
}

/** Letters (Latin script), spaces, hyphens and apostrophes only. */
function valid_place_name(string $value): bool
{
    $v = trim($value);
    $len = mb_strlen($v);
    return $len >= 2 && $len <= 60
        && preg_match("/^[\p{Latin}\p{M}'\- ]+$/u", $v) === 1;
}

function valid_display_name(string $value): bool
{
    $v = trim($value);
    $len = mb_strlen($v);
    return $len >= 2 && $len <= 50
        && preg_match("/^[\p{Latin}\p{M}'\- ]+$/u", $v) === 1;
}

/** Strip control characters and tags, trim, cap the length. */
function sanitise_free_text(?string $value, int $maxLength = 300): string
{
    $out = preg_replace('/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/u', '', $value ?? '');
    $out = preg_replace('/<[^>]*>/u', '', $out ?? '');
    $out = trim($out ?? '');
    return mb_substr($out, 0, $maxLength);
}

/** Parse an ISO-8601-ish datetime; null when invalid. */
function parse_datetime(?string $value): ?DateTimeImmutable
{
    if ($value === null || trim($value) === '') {
        return null;
    }
    try {
        return new DateTimeImmutable($value);
    } catch (Exception) {
        return null;
    }
}

/** A positive integer from the query string, or a 422. */
function query_id(string $key = 'id'): int
{
    $value = $_GET[$key] ?? null;
    if (!is_string($value) || !ctype_digit($value) || (int) $value < 1) {
        json_error('validation', 'A valid ' . $key . ' is required.', 422);
    }
    return (int) $value;
}

/** A positive integer from the JSON body, or a 422. */
function body_id(array $body, string $key = 'id'): int
{
    $value = $body[$key] ?? null;
    if (is_string($value) && ctype_digit($value)) {
        $value = (int) $value;
    }
    if (!is_int($value) || $value < 1) {
        json_error('validation', 'A valid ' . $key . ' is required.', 422);
    }
    return $value;
}
