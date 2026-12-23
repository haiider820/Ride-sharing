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
$out = [];
foreach ($rows as $row) {
    $reviewer = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $row['from_user_id']]);
    $out[] = review_out($row, $reviewer);
}
json_success($out);
