<?php
/**
 * Seed the MySQL database with demo data and the admin account.
 *
 * Run from the server (CLI only):
 *   php /var/www/co-ride/seed.php
 *
 * Safe to run repeatedly: the demo users and their rides are removed and
 * recreated first; the admin account is created or its password reset to
 * ADMIN_PASSWORD; a default fare rule is ensured.
 *
 * Demo users get random passwords, so they cannot be signed into; they
 * exist to give the feed realistic content.
 */
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require_once __DIR__ . '/config.php';
require_once __DIR__ . '/api/db.php';
require_once __DIR__ . '/api/lib/pricing.php';

$users = [
    // [name, email, city, verified]
    ['Ayesha Khan', 'ayesha@co-ride.demo', 'Lahore', true],
    ['Bilal Ahmed', 'bilal@co-ride.demo', 'Karachi', true],
    ['Sara Malik', 'sara@co-ride.demo', 'Islamabad', false],
    ['Usman Tariq', 'usman@co-ride.demo', 'Rawalpindi', true],
    ['Hina Raza', 'hina@co-ride.demo', 'Islamabad', true],
    ['Ali Raza', 'ali@co-ride.demo', 'Lahore', false],
];

// [user index, origin, destination, hours ahead, notes, limit, vehicle,
//  fare split, accepts package, package terms, distance km]
$statuses = [
    [0, 'DHA Phase 5, Lahore', 'Rawalpindi', 27, 'Going to Rawalpindi tomorrow at 3 PM. Splitting fuel, one seat free.', 2, 'Honda City', 1, 0, '', 380],
    [1, 'Gulshan-e-Iqbal, Karachi', 'Hyderabad', 5, 'Morning run to Hyderabad, leaving after Fajr. Boot space free for one parcel.', 3, 'Suzuki Swift', 1, 1, 'Boot space for one parcel up to 15 kg. No fragile items, please.', 165],
    [2, 'F-7, Islamabad', 'Murree', 48, 'Weekend Murree trip, looking for one companion. Women only, please.', 1, null, 0, 0, '', 65],
    [3, 'Satellite Town, Rawalpindi', 'Lahore', 31, 'Driving to Lahore, two seats free. Can pick up near Faizabad.', 2, 'Toyota Corolla', 1, 0, '', 380],
    [4, 'H-12, Islamabad', 'Lahore', 72, 'Heading home to Lahore after exams. No vehicle, happy to split a car.', 1, null, 0, 1, 'Small parcel welcome if it fits in the boot.', 380],
    [5, 'Gulberg, Lahore', 'Multan', 25, 'First trip on CO-Ride, going to Multan to see family.', 2, null, 0, 0, '', 340],
];

/** Remove a user and everything that references them (FK-safe order). */
function remove_user_data(int $id): void
{
    $rides = "SELECT id FROM ride_statuses WHERE user_id = $id";
    $requests = "SELECT id FROM ride_requests WHERE requester_id = $id OR ride_status_id IN ($rides)";
    $chats = "SELECT id FROM chats WHERE ride_request_id IN ($requests)";
    q("DELETE FROM chat_messages WHERE chat_id IN ($chats)");
    q("DELETE FROM chats WHERE ride_request_id IN ($requests)");
    q("DELETE FROM ride_requests WHERE requester_id = $id OR ride_status_id IN ($rides)");
    q("DELETE FROM reviews WHERE from_user_id = $id OR to_user_id = $id OR ride_status_id IN ($rides)");
    q("DELETE FROM reports WHERE reporter_id = $id OR reported_user_id = $id");
    q("DELETE FROM blocks WHERE blocker_id = $id OR blocked_id = $id");
    q("DELETE FROM sos_events WHERE user_id = $id");
    q("DELETE FROM payments WHERE payer_id = $id OR payee_id = $id");
    q("DELETE FROM refresh_tokens WHERE user_id = $id");
    q("DELETE FROM device_tokens WHERE user_id = $id");
    q("DELETE FROM ride_statuses WHERE user_id = $id");
    q('DELETE FROM users WHERE id = ?', [$id]);
}

// --- Demo users + rides ---------------------------------------------------
foreach ($users as [$name, $email]) {
    $existing = fetch_one('SELECT id FROM users WHERE email = ? OR name = ?', [$email, $name]);
    if ($existing !== null) {
        remove_user_data((int) $existing['id']);
    }
}

$ids = [];
foreach ($users as [$name, $email, $city, $verified]) {
    $ids[] = insert_row('users', [
        'name' => $name,
        'email' => $email,
        'password_hash' => password_hash(bin2hex(random_bytes(24)), PASSWORD_BCRYPT),
        'photo_url' => 'https://example.com/photos/' . strtolower(explode(' ', $name)[0]) . '.jpg',
        'city' => $city,
        'is_verified' => $verified ? 1 : 0,
        'rating_sum' => 18,
        'rating_count' => 4,
        'trip_count' => 6,
    ]);
}

$now = time();
foreach ($statuses as $row) {
    [
        $ui, $origin, $destination, $hours, $notes, $limit,
        $vehicle, $fareSplit, $acceptsPackage, $terms, $distance,
    ] = $row;
    $departure = date('Y-m-d H:i:s', $now + $hours * 3600);
    $data = [
        'user_id' => $ids[$ui],
        'origin_text' => $origin,
        'destination_text' => $destination,
        'departure_time' => $departure,
        'notes' => $notes,
        'companion_limit' => $limit,
        'has_vehicle' => $vehicle !== null ? 1 : 0,
        'vehicle_details' => $vehicle,
        'fare_split' => $fareSplit,
        'accepts_package' => $acceptsPackage,
        'package_terms' => $terms,
        'status' => 'active',
    ] + fare_fields((float) $distance, 'car', strtotime($departure));
    insert_row('ride_statuses', $data);
}
echo 'Seeded ' . count($users) . ' users and ' . count($statuses) . " statuses.\n";

// --- Admin account ---------------------------------------------------------
$adminEmail = defined('ADMIN_EMAIL') ? ADMIN_EMAIL : '';
$adminPassword = defined('ADMIN_PASSWORD') ? ADMIN_PASSWORD : '';
if ($adminEmail === '' || $adminPassword === '') {
    fwrite(STDERR, "ADMIN_EMAIL/ADMIN_PASSWORD not set in config.php - no admin seeded.\n");
} else {
    $email = strtolower(trim($adminEmail));
    $admin = fetch_one('SELECT * FROM users WHERE email = ?', [$email]);
    if ($admin === null) {
        $id = insert_row('users', [
            'name' => defined('ADMIN_NAME') ? ADMIN_NAME : 'CO-Ride Admin',
            'email' => $email,
            'password_hash' => password_hash($adminPassword, PASSWORD_BCRYPT),
            'city' => defined('ADMIN_CITY') ? ADMIN_CITY : 'Lahore',
            'is_verified' => 1,
            'role' => 'admin',
        ]);
    } else {
        $id = (int) $admin['id'];
        update_row('users', $id, [
            'password_hash' => password_hash($adminPassword, PASSWORD_BCRYPT),
            'role' => 'admin',
            'is_suspended' => 0,
        ]);
    }
    echo "Admin account ready: $email (id $id)\n";
}

// --- Default fare rule -----------------------------------------------------
get_or_create_rule();
echo "Fare rule ready.\n";
