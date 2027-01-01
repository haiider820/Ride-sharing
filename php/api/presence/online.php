<?php
/** Driver mode: go online with a live position and available seats. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
require_verified_driver($user);

$body = request_body();
$lat = (float) ($body['lat'] ?? 0);
$lng = (float) ($body['lng'] ?? 0);
require_pakistan($lat, $lng);
$vehicle = (string) ($body['vehicle_type'] ?? ($user['vehicle_type'] ?? 'car'));
if (!in_array($vehicle, ['car', 'bike', 'van'], true)) {
    json_error('validation', 'Invalid vehicle type.', 422);
}
$seats = max(1, min(6, (int) ($body['seats_available'] ?? 1)));

q(
    'INSERT INTO driver_presence (user_id, lat, lng, vehicle_type, seats_available, is_online)
     VALUES (?, ?, ?, ?, ?, 1)
     ON DUPLICATE KEY UPDATE lat = VALUES(lat), lng = VALUES(lng),
       vehicle_type = VALUES(vehicle_type), seats_available = VALUES(seats_available),
       is_online = 1',
    [(int) $user['id'], $lat, $lng, $vehicle, $seats]
);
$row = fetch_one('SELECT * FROM driver_presence WHERE user_id = ?', [(int) $user['id']]);
json_success(presence_out(with_joined_user($row, $user), $user));
