<?php
/** My driver-mode presence (null when never online). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$row = fetch_one('SELECT * FROM driver_presence WHERE user_id = ?', [(int) $user['id']]);
json_success($row === null ? null : presence_out(with_joined_user($row, $user), $user));
