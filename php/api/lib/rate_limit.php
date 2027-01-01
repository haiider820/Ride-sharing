<?php
/**
 * Fixed-window rate limiting backed by the MySQL rate_limits table.
 *
 * No framework middleware is available in plain PHP, so each sensitive
 * endpoint calls rate_limit() with a key such as "login:203.0.113.5" or
 * "status_create:42" before doing any work.
 *
 * The count is one atomic upsert: the window resets inside the same
 * statement when it has expired, otherwise the counter increments
 * (capped just past the limit). Parallel requests can no longer slip
 * through a read-then-write gap. Stale rows are pruned by jobs/expire.php.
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
    // Assignment order matters in MySQL: counter is evaluated against the
    // OLD window_start, then window_start itself is reset if expired.
    q(
        'INSERT INTO rate_limits (limit_key, counter, window_start)
         VALUES (?, 1, NOW())
         ON DUPLICATE KEY UPDATE
           counter = IF(window_start + INTERVAL ? SECOND <= NOW(),
                        1, LEAST(counter + 1, ?)),
           window_start = IF(window_start + INTERVAL ? SECOND <= NOW(),
                             NOW(), window_start)',
        [$key, $windowSeconds, $max + 1, $windowSeconds]
    );
    $row = fetch_one(
        'SELECT counter, window_start FROM rate_limits WHERE limit_key = ?',
        [$key]
    );
    if ($row !== null && (int) $row['counter'] > $max) {
        $retry = max(1, strtotime((string) $row['window_start']) + $windowSeconds - time());
        header('Retry-After: ' . $retry);
        json_error('rate_limited', 'Too many requests. Try again later.', 429);
    }
}
