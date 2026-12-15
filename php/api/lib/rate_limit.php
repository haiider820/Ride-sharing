<?php
/**
 * Fixed-window rate limiting backed by the MySQL rate_limits table.
 *
 * No framework middleware is available in plain PHP, so each sensitive
 * endpoint calls rate_limit() with a key such as "login:203.0.113.5" or
 * "status_create:42" before doing any work.
 */
declare(strict_types=1);

require_once __DIR__ . '/response.php';
require_once __DIR__ . '/../db.php';

/**
 * Count one hit for $key and respond 429 once $max hits happened inside
 * the window.
 */
function rate_limit(string $key, int $max, int $windowSeconds): void
{
    $row = fetch_one(
        'SELECT counter, window_start FROM rate_limits WHERE limit_key = ?',
        [$key]
    );
    $now = time();
    if ($row === null || strtotime($row['window_start']) + $windowSeconds <= $now) {
        q(
            'INSERT INTO rate_limits (limit_key, counter, window_start)
             VALUES (?, 1, NOW())
             ON DUPLICATE KEY UPDATE counter = 1, window_start = NOW()',
            [$key]
        );
        return;
    }
    if ((int) $row['counter'] >= $max) {
        $retry = max(1, strtotime($row['window_start']) + $windowSeconds - $now);
        header('Retry-After: ' . $retry);
        json_error('rate_limited', 'Too many requests. Try again later.', 429);
    }
    q('UPDATE rate_limits SET counter = counter + 1 WHERE limit_key = ?', [$key]);
}
