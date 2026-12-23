<?php
/** Driver mode: go offline (stop appearing to nearby riders). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
q('UPDATE driver_presence SET is_online = 0 WHERE user_id = ?', [(int) $user['id']]);
json_success(['online' => false]);
