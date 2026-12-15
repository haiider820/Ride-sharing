<?php
/** Ids of the users you blocked. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT blocked_id FROM blocks WHERE blocker_id = ? ORDER BY created_at DESC',
    [(int) $user['id']]
);
json_success(array_map(fn (array $r): string => (string) $r['blocked_id'], $rows));
