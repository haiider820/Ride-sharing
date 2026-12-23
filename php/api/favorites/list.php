<?php
/** The people you marked as favourite rider/driver, newest first. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT u.* FROM favorites f
     JOIN users u ON u.id = f.favorite_user_id
     WHERE f.user_id = ? ORDER BY f.created_at DESC LIMIT 200',
    [(int) $user['id']]
);
json_success(array_map(fn (array $u): array => public_user($u, $user), $rows));
