<?php
/** My trusted emergency contacts (max 5). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$rows = fetch_all(
    'SELECT id, name, phone, relation, created_at
     FROM emergency_contacts WHERE user_id = ? ORDER BY created_at ASC',
    [(int) $user['id']]
);
json_success(array_map(static fn (array $r): array => [
    'id' => (string) $r['id'],
    'name' => $r['name'],
    'phone' => $r['phone'],
    'relation' => $r['relation'],
    'created_at' => $r['created_at'],
], $rows));
