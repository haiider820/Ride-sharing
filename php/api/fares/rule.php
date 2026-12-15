<?php
/** The current pricing rule (read-only for regular users). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

require_auth();
json_success(fare_rule_out(get_or_create_rule()));
