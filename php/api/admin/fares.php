<?php
/**
 * Admin pricing rule.
 *   GET  current rule
 *   PUT  {base_fare?, per_km?, ...} update any fields
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__, 2) . '/admin/includes/audit.php';

$admin = require_admin();

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    json_success(fare_rule_out(get_or_create_rule()));
}

require_method('PUT');
$body = request_body();
$rule = get_or_create_rule();

$fields = [
    'base_fare', 'per_km', 'per_minute', 'minimum_fare',
    'car_multiplier', 'bike_multiplier', 'van_multiplier',
    'peak_multiplier', 'night_multiplier', 'commission_percent',
];
$data = [];
foreach ($fields as $field) {
    if (array_key_exists($field, $body) && $body[$field] !== null) {
        $value = round((float) $body[$field], 2);
        if ($value < 0) {
            json_error('validation', 'Values cannot be negative.', 422);
        }
        $data[$field] = $value;
    }
}
foreach (['night_start_hour', 'night_end_hour'] as $field) {
    if (array_key_exists($field, $body) && $body[$field] !== null) {
        $hour = (int) $body[$field];
        if ($hour < 0 || $hour > 23) {
            json_error('validation', 'Hours must be 0-23.', 422);
        }
        $data[$field] = $hour;
    }
}
if (isset($data['commission_percent']) && $data['commission_percent'] > 100) {
    json_error('validation', 'Commission cannot exceed 100%.', 422);
}
if ($data !== []) {
    update_row('fare_rules', (int) $rule['id'], $data);
    fare_rule_cache_clear();
    admin_audit('fares.update', 'fare_rule', $rule['id'], json_encode($data), (int) $admin['id']);
}
json_success(fare_rule_out(get_or_create_rule()));
