<?php
/** Common include for every API endpoint. */
declare(strict_types=1);

require_once dirname(__DIR__, 2) . '/config.php';
require_once dirname(__DIR__) . '/db.php';
require_once __DIR__ . '/response.php';
require_once __DIR__ . '/jwt.php';
require_once __DIR__ . '/validate.php';
require_once __DIR__ . '/geo_bounds.php';
require_once __DIR__ . '/auth.php';
require_once __DIR__ . '/rate_limit.php';
require_once __DIR__ . '/pricing.php';
require_once __DIR__ . '/rides.php';
require_once __DIR__ . '/extras.php';
require_once __DIR__ . '/events.php';
require_once __DIR__ . '/hail.php';
