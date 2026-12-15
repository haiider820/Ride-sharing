<?php
/** Earnings dashboard: today, this week, all time, commission, recent. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
json_success(earnings_out($user));
