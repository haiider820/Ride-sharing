<?php
/** Your withdrawal requests and their admin decision. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT * FROM withdrawal_requests WHERE user_id = ? ORDER BY created_at DESC LIMIT 50',
    [(int) $user['id']]
);
json_success(array_map(fn (array $w): array => withdrawal_out($w), $rows));
