<?php
/** A user's public profile. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$id = query_id();
$target = fetch_one('SELECT * FROM users WHERE id = ?', [$id]);
if ($target === null) {
    json_error('not_found', 'User not found.', 404);
}
json_success(public_user($target, $user));
