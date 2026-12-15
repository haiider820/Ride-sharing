<?php
/** Your driver profile: verification state plus today/week earnings. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
json_success(driver_out($user));
