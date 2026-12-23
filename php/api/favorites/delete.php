<?php
/** Remove a user from your favourites. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('DELETE');

$user = require_auth();
$targetId = query_id('favorite_user_id');
q(
    'DELETE FROM favorites WHERE user_id = ? AND favorite_user_id = ?',
    [(int) $user['id'], $targetId]
);
json_success(['favorited' => false, 'user_id' => (string) $targetId]);
