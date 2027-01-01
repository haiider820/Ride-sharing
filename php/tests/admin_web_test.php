<?php
/**
 * HTTP test pass for the admin web app.
 *
 * Run on the server while a dev server serves the admin folder:
 *   php -S 0.0.0.0:8030 -t /var/www/co-ride/admin &
 *   php /var/www/co-ride/tests/admin_web_test.php
 *
 * Checks authentication, CSRF, every page rendering, and each write
 * action (suspend, wallet, driver approval, report, SOS, ride cancel,
 * fare edit), then removes its fixtures.
 */
declare(strict_types=1);

$BASE = getenv('ADMIN_BASE') ?: 'http://127.0.0.1:8030';
$root = dirname(__DIR__);
require_once $root . '/config.php';

$pdo = new PDO(
    'mysql:host=' . DB_HOST . (defined('DB_PORT') ? ';port=' . (int) DB_PORT : '') . ';dbname=' . DB_NAME . ';charset=utf8mb4',
    DB_USER,
    DB_PASS,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);

$fail = 0;
$pass = 0;
function check(string $label, bool $cond, string $extra = ''): void
{
    global $fail, $pass;
    if ($cond) {
        $pass++;
        echo "PASS  $label\n";
    } else {
        $fail++;
        echo "FAIL  $label" . ($extra !== '' ? "  [$extra]" : '') . "\n";
    }
}

function cleanup(PDO $pdo): void
{
    $ids = $pdo->query("SELECT id FROM users WHERE email LIKE '%@api-test.local'")
        ->fetchAll(PDO::FETCH_COLUMN);
    if ($ids === []) {
        return;
    }
    $in = implode(',', array_map('intval', $ids));
    $rides = "SELECT id FROM ride_statuses WHERE user_id IN ($in)";
    $reqs = "SELECT id FROM ride_requests WHERE requester_id IN ($in) OR ride_status_id IN ($rides)";
    $chats = "SELECT id FROM chats WHERE ride_request_id IN ($reqs)";
    $pdo->exec("DELETE FROM chat_messages WHERE chat_id IN ($chats)");
    $pdo->exec("DELETE FROM chats WHERE ride_request_id IN ($reqs)");
    $pdo->exec("DELETE FROM ride_requests WHERE requester_id IN ($in) OR ride_status_id IN ($rides)");
    $pdo->exec("DELETE FROM ride_locations WHERE ride_status_id IN ($rides)");
    $pdo->exec("DELETE FROM ride_location_points WHERE ride_status_id IN ($rides)");
    $pdo->exec("DELETE FROM files WHERE owner_id IN ($in)");
    $pdo->exec("DELETE FROM reviews WHERE from_user_id IN ($in) OR to_user_id IN ($in) OR ride_status_id IN ($rides)");
    $pdo->exec("DELETE FROM reports WHERE reporter_id IN ($in) OR reported_user_id IN ($in)");
    $pdo->exec("DELETE FROM blocks WHERE blocker_id IN ($in) OR blocked_id IN ($in)");
    $pdo->exec("DELETE FROM refresh_tokens WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM device_tokens WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM sos_notifications WHERE sos_id IN (SELECT id FROM sos_events WHERE user_id IN ($in))");
    $pdo->exec("DELETE FROM sos_events WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM wallet_ledger WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM auth_tokens WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM emergency_contacts WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM favorites WHERE user_id IN ($in) OR favorite_user_id IN ($in)");
    $pdo->exec("DELETE FROM driver_presence WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM hail_bids WHERE driver_id IN ($in) OR hail_id IN (SELECT id FROM hail_requests WHERE rider_id IN ($in))");
    $pdo->exec("DELETE FROM hail_requests WHERE rider_id IN ($in)");
    $pdo->exec("DELETE FROM payments WHERE payer_id IN ($in) OR payee_id IN ($in)");
    $pdo->exec("DELETE FROM withdrawal_requests WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM ride_statuses WHERE user_id IN ($in)");
    $pdo->exec("DELETE FROM users WHERE id IN ($in)");
}

$cookie = tempnam(sys_get_temp_dir(), 'co_ride_cookie');

/** @return array{0:int,1:string,2:string} [status, body, redirect target] */
function http(string $path, ?array $post = null): array
{
    global $BASE, $cookie;
    $ch = curl_init($BASE . '/' . $path);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_COOKIEJAR => $cookie,
        CURLOPT_COOKIEFILE => $cookie,
        CURLOPT_TIMEOUT => 20,
    ]);
    if ($post !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($post));
    }
    $body = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $redirect = (string) curl_getinfo($ch, CURLINFO_REDIRECT_URL);
    curl_close($ch);
    return [$code, (string) $body, $redirect];
}

function csrf_from(string $html): string
{
    return preg_match('/name="csrf" value="([a-f0-9]+)"/', $html, $m) ? $m[1] : '';
}

cleanup($pdo);

// --- Fixtures ------------------------------------------------------------
$sfx = substr((string) time(), -6) . random_int(100, 999);
$adminEmail = "admin$sfx@api-test.local";
$targetEmail = "target$sfx@api-test.local";

$stmt = $pdo->prepare("INSERT INTO users (name, email, password_hash, role, city) VALUES (?, ?, ?, 'admin', 'Lahore')");
$stmt->execute(['Web Admin', $adminEmail, password_hash('Admin123!', PASSWORD_BCRYPT)]);
$adminId = (int) $pdo->lastInsertId();

$stmt = $pdo->prepare('INSERT INTO users (name, email, password_hash, city) VALUES (?, ?, ?, ?)');
$stmt->execute(['Target User', $targetEmail, password_hash('Passw0rd!', PASSWORD_BCRYPT), 'Lahore']);
$targetId = (int) $pdo->lastInsertId();

$stmt = $pdo->prepare("INSERT INTO users (name, email, password_hash, driver_status, vehicle_type, vehicle_model, licence_number) VALUES (?, ?, ?, 'pending', 'car', 'Suzuki Alto', 'LHR-999')");
$stmt->execute(['Pending Driver', "driver$sfx@api-test.local", password_hash('Passw0rd!', PASSWORD_BCRYPT)]);
$driverId = (int) $pdo->lastInsertId();

$stmt = $pdo->prepare("INSERT INTO ride_statuses (user_id, origin_text, destination_text, departure_time, companion_limit, status) VALUES (?, 'Lahore', 'Multan', DATE_ADD(NOW(), INTERVAL 3 HOUR), 2, 'active')");
$stmt->execute([$targetId]);
$rideId = (int) $pdo->lastInsertId();

$stmt = $pdo->prepare("INSERT INTO reports (reporter_id, reported_user_id, ride_status_id, reason, details) VALUES (?, ?, ?, 'spam', 'Web test report')");
$stmt->execute([$targetId, $driverId, $rideId]);
$reportId = (int) $pdo->lastInsertId();

$stmt = $pdo->prepare("INSERT INTO sos_events (user_id, ride_status_id, share_token, message) VALUES (?, ?, ?, 'Web SOS test')");
$stmt->execute([$targetId, $rideId, bin2hex(random_bytes(16))]);
$sosId = (int) $pdo->lastInsertId();

// --- Authentication ------------------------------------------------------
[$code] = http('index.php');
check('unauthenticated admin page redirects to login', $code === 302);

[$code, $html] = http('login.php');
check('login page renders', $code === 200 && str_contains($html, 'Safar Admin'));
$token = csrf_from($html);
check('login page has a CSRF token', $token !== '');

[$code] = http('login.php', ['email' => $adminEmail, 'password' => 'Admin123!']);
check('login without CSRF is rejected', $code === 400);

[$code, $html] = http('login.php', ['csrf' => $token, 'email' => $adminEmail, 'password' => 'nope']);
check('wrong password shows an error', $code === 200 && str_contains($html, 'Incorrect email or password'));

[$code, $html] = http('login.php', ['csrf' => $token, 'email' => $targetEmail, 'password' => 'Passw0rd!']);
check('non-admin cannot sign in', $code === 200 && str_contains($html, 'Incorrect email or password'));

[$code, , $loc] = http('login.php', ['csrf' => $token, 'email' => $adminEmail, 'password' => 'Admin123!']);
check('admin login redirects to the dashboard', $code === 302 && str_contains($loc, 'index.php'));

// --- Pages ---------------------------------------------------------------
[$code, $html] = http('index.php');
check('overview renders stats', $code === 200 && str_contains($html, 'Overview') && str_contains($html, 'Users'));

foreach (['users', 'drivers', 'rides', 'reports', 'sos', 'fares', 'payments', 'withdrawals'] as $page) {
    [$code, $html] = http($page . '.php');
    check("$page page renders", $code === 200 && str_contains($html, '<main>'), 'code=' . $code);
}

// --- Writes --------------------------------------------------------------
[$code] = http('users_action.php', ['id' => $targetId, 'action' => 'suspend']);
check('action without CSRF is rejected', $code === 400);

[, $html] = http('users.php');
$token = csrf_from($html);

[$code] = http('users_action.php', ['csrf' => $token, 'id' => $targetId, 'action' => 'suspend']);
$suspended = (int) $pdo->query("SELECT is_suspended FROM users WHERE id = $targetId")->fetchColumn();
check('admin suspends a user from the web app', $code === 302 && $suspended === 1);
http('users_action.php', ['csrf' => $token, 'id' => $targetId, 'action' => 'suspend']);
$suspended = (int) $pdo->query("SELECT is_suspended FROM users WHERE id = $targetId")->fetchColumn();
check('admin unsuspends a user', $suspended === 0);

[$code, , $loc] = http('users_action.php', ['csrf' => $token, 'id' => $adminId, 'action' => 'suspend']);
$stillAdmin = (int) $pdo->query("SELECT is_suspended FROM users WHERE id = $adminId")->fetchColumn();
check('admin cannot suspend themselves', $stillAdmin === 0 && str_contains($loc, 'msg=self'));

http('users_action.php', ['csrf' => $token, 'id' => $targetId, 'action' => 'wallet', 'amount' => '500']);
$balance = (float) $pdo->query("SELECT wallet_balance FROM users WHERE id = $targetId")->fetchColumn();
check('wallet adjustment from the web app', $balance === 500.0);

// Withdrawals: an admin approves before any money leaves the wallet.
$pdo->exec("INSERT INTO withdrawal_requests (user_id, amount) VALUES ($targetId, 200)");
$withdrawalId = (int) $pdo->lastInsertId();
[$code, $html] = http('withdrawals.php?status=pending');
check('withdrawals page renders the request', $code === 200 && str_contains($html, 'Rs 200'));
$token = csrf_from($html);
http('withdrawals.php?status=pending', ['csrf' => $token, 'id' => $withdrawalId, 'action' => 'approve']);
$after = (float) $pdo->query("SELECT wallet_balance FROM users WHERE id = $targetId")->fetchColumn();
$wStatus = (string) $pdo->query("SELECT status FROM withdrawal_requests WHERE id = $withdrawalId")->fetchColumn();
check('withdrawal approved from the web app', $after === 300.0 && $wStatus === 'approved', "balance=$after status=$wStatus");

[, $html] = http('drivers.php?status=pending');
$token = csrf_from($html);
http('drivers.php?status=pending', ['csrf' => $token, 'id' => $driverId, 'action' => 'approve']);
$driverStatus = (string) $pdo->query("SELECT driver_status FROM users WHERE id = $driverId")->fetchColumn();
$driverVerified = (int) $pdo->query("SELECT is_driver_verified FROM users WHERE id = $driverId")->fetchColumn();
check('driver approved from the web app', $driverStatus === 'approved' && $driverVerified === 1);

[, $html] = http('reports.php');
$token = csrf_from($html);
http('reports.php', ['csrf' => $token, 'id' => $reportId, 'decision' => 'resolved', 'admin_note' => 'Checked']);
$report = $pdo->query("SELECT status, admin_note FROM reports WHERE id = $reportId")->fetch(PDO::FETCH_ASSOC);
check('report resolved with a note', $report['status'] === 'resolved' && $report['admin_note'] === 'Checked');

[, $html] = http('sos.php');
$token = csrf_from($html);
http('sos.php', ['csrf' => $token, 'id' => $sosId]);
$sosStatus = (string) $pdo->query("SELECT status FROM sos_events WHERE id = $sosId")->fetchColumn();
check('SOS resolved from the web app', $sosStatus === 'resolved');

[, $html] = http('rides.php?status=active');
$token = csrf_from($html);
http('rides.php?status=active', ['csrf' => $token, 'id' => $rideId]);
$rideStatus = (string) $pdo->query("SELECT status FROM ride_statuses WHERE id = $rideId")->fetchColumn();
check('ride cancelled from the web app', $rideStatus === 'cancelled');

[, $html] = http('fares.php');
$token = csrf_from($html);
http('fares.php', [
    'csrf' => $token,
    'base_fare' => '130', 'per_km' => '35', 'per_minute' => '2', 'minimum_fare' => '150',
    'car_multiplier' => '1', 'bike_multiplier' => '0.6', 'van_multiplier' => '1.4',
    'peak_multiplier' => '1.3', 'night_multiplier' => '1.2', 'commission_percent' => '15',
    'night_start_hour' => '22', 'night_end_hour' => '6',
]);
$baseFare = (float) $pdo->query('SELECT base_fare FROM fare_rules ORDER BY id LIMIT 1')->fetchColumn();
check('fare rule edited from the web app', $baseFare === 130.0);
http('fares.php', [
    'csrf' => $token,
    'base_fare' => '100', 'per_km' => '35', 'per_minute' => '2', 'minimum_fare' => '150',
    'car_multiplier' => '1', 'bike_multiplier' => '0.6', 'van_multiplier' => '1.4',
    'peak_multiplier' => '1.3', 'night_multiplier' => '1.2', 'commission_percent' => '15',
    'night_start_hour' => '22', 'night_end_hour' => '6',
]);

[$code] = http('logout.php');
check('logout redirects', $code === 302);
[$code] = http('users.php');
check('after logout the page redirects to login', $code === 302);

@unlink($cookie);
cleanup($pdo);
echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
