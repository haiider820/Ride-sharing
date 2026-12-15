<?php
/** The signed-in user's own account. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
json_success(public_user($user, $user));
