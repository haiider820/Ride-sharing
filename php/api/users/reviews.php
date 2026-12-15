<?php
/** Reviews written about a user, newest first. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

require_auth();
$id = query_id();
$rows = fetch_all(
    'SELECT * FROM reviews WHERE to_user_id = ? ORDER BY created_at DESC LIMIT 100',
    [$id]
);
json_success(array_map('review_out', $rows));
