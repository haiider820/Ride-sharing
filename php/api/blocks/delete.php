<?php
/** Unblock a user. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('DELETE');

$user = require_auth();
$blockedId = query_id('blocked_id');
q(
    'DELETE FROM blocks WHERE blocker_id = ? AND blocked_id = ?',
    [(int) $user['id'], $blockedId]
);
json_success(['message' => 'User unblocked.']);
