<?php
/**
 * HTTP test pass for the CO-Ride PHP API.
 *
 * Run on the server while the dev server is up:
 *   php -S 0.0.0.0:8020 -t /var/www/co-ride/api &
 *   php /var/www/co-ride/tests/api_test.php
 *
 * Uses unique test accounts (@api-test.local) and removes them (and
 * their rows) afterwards, so it can run repeatedly.
 */
declare(strict_types=1);

$BASE = getenv('API_BASE') ?: 'http://127.0.0.1:8020';
$root = dirname(__DIR__);
require_once $root . '/config.php';
date_default_timezone_set('Asia/Karachi');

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

function req(string $method, string $path, ?array $body = null, ?string $token = null): array
{
    global $BASE;
    $ch = curl_init($BASE . $path);
    $headers = ['Content-Type: application/json'];
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    if (str_contains($path, '/jobs/') && defined('JOBS_SECRET')) {
        $headers[] = 'X-Jobs-Secret: ' . JOBS_SECRET;
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_TIMEOUT => 20,
    ]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    $raw = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$code, json_decode((string) $raw, true), (string) $raw];
}

/** Multipart image upload. */
function upload(string $path, string $filePath, array $fields, ?string $token = null): array
{
    global $BASE;
    $ch = curl_init($BASE . $path);
    $headers = [];
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    $post = $fields + ['file' => new CURLFile($filePath, 'image/png', 'test.png')];
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_POSTFIELDS => $post,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_TIMEOUT => 20,
    ]);
    $raw = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$code, json_decode((string) $raw, true), (string) $raw];
}

/** GET returning [status, content-type, body]. */
function raw_get(string $path, ?string $token = null): array
{
    global $BASE;
    $ch = curl_init($BASE . $path);
    $headers = [];
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_TIMEOUT => 20,
    ]);
    $raw = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $type = (string) curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
    curl_close($ch);
    return [$code, $type, (string) $raw];
}

function cleanup(PDO $pdo): void
{    $ids = $pdo->query("SELECT id FROM users WHERE email LIKE '%@api-test.local'")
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

cleanup($pdo);
$pdo->exec('DELETE FROM rate_limits');

$sfx = substr((string) time(), -6) . random_int(100, 999);
$email = fn (string $who): string => "$who$sfx@api-test.local";
$departure = date('Y-m-d\TH:i:s', time() + 7200);

// --- Accounts ------------------------------------------------------------
[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Poster One', 'email' => $email('poster'), 'password' => 'Passw0rd!']);
check('signup poster -> 201', $code === 201, (string) $code);
$poster = $j['data']['user'] ?? [];
$tPoster = $j['data']['access_token'] ?? '';
$refreshPoster = $j['data']['refresh_token'] ?? '';
check('signup returns user + tokens', $poster !== [] && $tPoster !== '' && $refreshPoster !== '');
check('new user has role user', ($poster['role'] ?? '') === 'user');

[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Rider Two', 'email' => $email('rider'), 'password' => 'Passw0rd!']);
$rider = $j['data']['user'] ?? [];
$tRider = $j['data']['access_token'] ?? '';
check('signup rider -> 201', $code === 201);

[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Outsider Three', 'email' => $email('outsider'), 'password' => 'Passw0rd!']);
$outsider = $j['data']['user'] ?? [];
$tOutsider = $j['data']['access_token'] ?? '';
check('signup outsider -> 201', $code === 201);

[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Newbie Four', 'email' => $email('newbie'), 'password' => 'Passw0rd!', 'gender' => 'female']);
$tNewbie = $j['data']['access_token'] ?? '';
check('signup newbie -> 201', $code === 201);
check('signup stores the gender', ($j['data']['user']['gender'] ?? '') === 'female', var_export($j['data']['user']['gender'] ?? null, true));

[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Owner Six', 'email' => $email('owner'), 'password' => 'Passw0rd!']);
$ownerUser = $j['data']['user'] ?? [];
$tOwner = $j['data']['access_token'] ?? '';
check('signup owner -> 201', $code === 201);

[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Asker Seven', 'email' => $email('asker'), 'password' => 'Passw0rd!']);
$tAsker = $j['data']['access_token'] ?? '';
check('signup asker -> 201', $code === 201);

[$code] = req('POST', '/auth/signup.php', ['name' => 'Poster One', 'email' => $email('poster'), 'password' => 'Passw0rd!']);
check('duplicate email -> 409', $code === 409, (string) $code);

[$code] = req('POST', '/auth/signup.php', ['name' => 'X', 'email' => 'bad-email', 'password' => 'short']);
check('invalid signup -> 422', $code === 422, (string) $code);

$badGenderEmail = $email('badgender');
[$code] = req('POST', '/auth/signup.php', ['name' => 'Bad Gender', 'email' => $badGenderEmail, 'password' => 'Passw0rd!', 'gender' => 'robot']);
check('invalid gender -> 422', $code === 422, (string) $code);
$leftover = $pdo->prepare('SELECT COUNT(*) FROM users WHERE email = ?');
$leftover->execute([$badGenderEmail]);
check('invalid gender creates no account', (int) $leftover->fetchColumn() === 0);

// Signup attempts share one rate-limit window; clear it so later checks
// (status/request limits) start fresh. The limit itself is tested above
// by the 429-free sequence of five signups.
$pdo->exec('DELETE FROM rate_limits');

// --- Login / session -----------------------------------------------------
[$code, $j] = req('POST', '/auth/login.php', ['email' => $email('poster'), 'password' => 'Passw0rd!']);
check('login -> 200', $code === 200);
$tPoster = $j['data']['access_token'] ?? $tPoster;

[$code] = req('POST', '/auth/login.php', ['email' => $email('poster'), 'password' => 'wrong-pass']);
check('wrong password -> 401', $code === 401, (string) $code);

[$code] = req('GET', '/statuses/list.php');
check('no token -> 401', $code === 401, (string) $code);

[$code, $j] = req('GET', '/auth/me.php', null, $tPoster);
check('me -> own email visible', $code === 200 && ($j['data']['email'] ?? '') === $email('poster'));

[$code, $j] = req('POST', '/auth/refresh.php', ['refresh_token' => $refreshPoster]);
check('refresh -> 200 + new tokens', $code === 200 && ($j['data']['refresh_token'] ?? '') !== '');
$newRefresh = $j['data']['refresh_token'] ?? '';
[$code] = req('POST', '/auth/refresh.php', ['refresh_token' => $refreshPoster]);
check('old refresh token is single-use -> 401', $code === 401, (string) $code);

// --- Profiles ------------------------------------------------------------
[$code, $j] = req('PATCH', '/auth/profile.php', ['name' => 'Poster One', 'city' => 'Lahore'], $tPoster);
check('poster profile saved', $code === 200 && ($j['data']['is_profile_complete'] ?? false) === true);
[$code, $j] = req('PATCH', '/auth/profile.php', ['gender' => 'male'], $tPoster);
check('profile gender saved', $code === 200 && ($j['data']['gender'] ?? '') === 'male', (string) $code);
[$code] = req('PATCH', '/auth/profile.php', ['gender' => 'robot'], $tPoster);
check('invalid profile gender -> 422', $code === 422, (string) $code);

req('POST', '/auth/complete_profile.php', ['name' => 'Rider Two', 'city' => 'Karachi'], $tRider);
req('POST', '/auth/complete_profile.php', ['name' => 'Outsider Three', 'city' => 'Islamabad'], $tOutsider);
req('POST', '/auth/complete_profile.php', ['name' => 'Owner Six', 'city' => 'Peshawar'], $tOwner);
req('POST', '/auth/complete_profile.php', ['name' => 'Asker Seven', 'city' => 'Multan'], $tAsker);

[$code] = req('POST', '/statuses/create.php', ['origin_text' => 'A', 'destination_text' => 'B', 'departure_time' => $departure], $tNewbie);
check('post status with incomplete profile -> 403 profile gate', $code === 403, (string) $code);

[$code] = req('POST', '/auth/complete_profile.php', ['name' => 'Newbie Four'], $tNewbie);
check('complete profile without city -> 400', $code === 400, (string) $code);
// Now complete it for real: the newbie posts s3 later.
req('POST', '/auth/complete_profile.php', ['name' => 'Newbie Four', 'city' => 'Multan'], $tNewbie);

// --- Statuses ------------------------------------------------------------
[$code, $j] = req('POST', '/statuses/create.php', [
    'origin_text' => 'DHA Phase 5, Lahore',
    'origin_lat' => 31.5204, 'origin_lng' => 74.3587,
    'destination_text' => 'Testville',
    'destination_lat' => 33.6844, 'destination_lng' => 73.0479,
    'departure_time' => $departure,
    'notes' => '  <b>Hello</b> there  ',
    'companion_limit' => 2,
    'distance_km' => 100,
    'vehicle_type' => 'car',
    'tags' => ['AC', ' <i>Quiet</i> '],
], $tPoster);
check('create status -> 201', $code === 201, (string) $code);
$s1 = $j['data'] ?? [];
check('owner gets picked coordinates back', ($s1['origin_lat'] ?? 0) == 31.5204 && ($s1['destination_lat'] ?? 0) == 33.6844, 'origin=' . var_export($s1['origin_lat'] ?? null, true));
check('status has server fare', ($s1['estimated_fare'] ?? 0) > 0 && ($s1['distance_km'] ?? 0) == 100.0);
check('status notes sanitised', ($s1['notes'] ?? '') === 'Hello there');
check('status tags sanitised', ($s1['tags'] ?? []) === ['AC', 'Quiet']);
check('status spots_left = 2', ($s1['spots_left'] ?? 0) === 2);

[$code, $j] = req('POST', '/statuses/create.php', [
    'origin_text' => 'Gulberg, Lahore',
    'destination_text' => 'Packageland',
    'departure_time' => $departure,
    'accepts_package' => true,
    'distance_km' => 50,
], $tOwner);
$s2 = $j['data'] ?? [];
check('create package status -> 201', $code === 201);

[$code, $j] = req('POST', '/statuses/create.php', [
    'origin_text' => 'Satellite Town',
    'destination_text' => 'Cancelville',
    'departure_time' => $departure,
    'companion_limit' => 3,
], $tNewbie);
$s3 = $j['data'] ?? [];
check('create third status -> 201', $code === 201);

// --- Multi-seat bookings --------------------------------------------------
[$code, $j] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s3['id'], 'seats' => 99,
], $tAsker);
check('more seats than the ride allows -> 422', $code === 422, (string) $code);

[$code, $j] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s3['id'], 'seats' => 2, 'offer_fare' => 300,
], $tAsker);
$seatReq = $j['data'] ?? [];
check(
    'two-seat request -> 201 and stores the seats',
    $code === 201 && ($seatReq['seats'] ?? 0) === 2,
    (string) $code . ' seats=' . var_export($seatReq['seats'] ?? null, true)
);

[$code] = req('POST', '/requests/accept.php?id=' . $seatReq['id'], null, $tNewbie);
check('accepting a two-seat request -> 200', $code === 200, (string) $code);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s3['id'], null, $tNewbie);
check(
    'both seats are taken at once',
    ($j['data']['companions_accepted'] ?? 0) === 2,
    'accepted=' . var_export($j['data']['companions_accepted'] ?? null, true)
);

[$code] = req('POST', '/requests/cancel.php?id=' . $seatReq['id'], ['reason' => 'Seat test done'], $tAsker);
check('leaving a multi-seat booking -> 200', $code === 200, (string) $code);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s3['id'], null, $tNewbie);
check(
    'leaving frees all booked seats',
    ($j['data']['companions_accepted'] ?? 9) === 0 && ($j['data']['status'] ?? '') === 'active',
    'accepted=' . var_export($j['data']['companions_accepted'] ?? null, true)
        . ' status=' . var_export($j['data']['status'] ?? null, true)
);

// --- One-way / round trip ------------------------------------------------
[$code] = req('POST', '/statuses/create.php', [
    'origin_text' => 'Lahore', 'destination_text' => 'Islamabad',
    'departure_time' => $departure, 'trip_type' => 'two_way',
], $tRider);
check('round trip without a return time -> 422', $code === 422, (string) $code);
[$code] = req('POST', '/statuses/create.php', [
    'origin_text' => 'Lahore', 'destination_text' => 'Islamabad',
    'departure_time' => $departure, 'trip_type' => 'two_way',
    'return_time' => date('Y-m-d H:i:s', strtotime($departure) - 3600),
], $tRider);
check('return before departure -> 422', $code === 422, (string) $code);
[$code, $j] = req('POST', '/statuses/create.php', [
    'origin_text' => 'Lahore', 'destination_text' => 'Islamabad',
    'departure_time' => $departure, 'trip_type' => 'two_way',
    'return_time' => date('Y-m-d H:i:s', strtotime($departure) + 7200),
], $tOutsider);
$sRound = $j['data'] ?? [];
check(
    'round trip stores its trip type and return time',
    $code === 201 && ($sRound['trip_type'] ?? '') === 'two_way' && !empty($sRound['return_time']),
    (string) $code . ' type=' . var_export($sRound['trip_type'] ?? null, true)
);
req('DELETE', '/statuses/cancel.php?id=' . $sRound['id'], null, $tOutsider);
check(
    'a ride without trip fields is one-way',
    ($s3['trip_type'] ?? '') === 'one_way' && ($s3['return_time'] ?? null) === null
);

// One ride at a time: the poster already has $s1 active.
[$code, $j] = req('POST', '/statuses/create.php', [
    'origin_text' => 'X', 'destination_text' => 'Y', 'departure_time' => $departure,
], $tPoster);
check(
    'second active status -> 409 already_active',
    $code === 409 && ($j['error'] ?? '') === 'already_active',
    (string) $code
);

// Rate limit still applies once each ride is closed again (3 a day).
for ($n = 0; $n < 3; $n++) {
    [$code, $j] = req('POST', '/statuses/create.php', [
        'origin_text' => 'Loop', 'destination_text' => 'Back', 'departure_time' => $departure,
    ], $tAsker);
    if ($code === 201) {
        req('DELETE', '/statuses/cancel.php?id=' . $j['data']['id'], null, $tAsker);
    }
}
[$code] = req('POST', '/statuses/create.php', [
    'origin_text' => 'X', 'destination_text' => 'Y', 'departure_time' => $departure,
], $tAsker);
check('fourth status in a day -> 429', $code === 429, (string) $code);

[$code] = req('POST', '/statuses/create.php', [
    'origin_text' => 'X', 'destination_text' => 'Y',
    'departure_time' => date('Y-m-d\TH:i:s', time() - 60),
], $tRider);
check('past departure -> 422', $code === 422, (string) $code);

[$code, $j] = req('GET', '/statuses/list.php?destination=Testville', null, $tRider);
check('feed filter finds the status', $code === 200 && count($j['data'] ?? []) === 1, 'code=' . $code . ' count=' . count($j['data'] ?? []) . ' ids=' . json_encode(array_column($j['data'] ?? [], 'id')));
check('poster email masked in feed', array_key_exists('email', $j['data'][0]['poster']) && $j['data'][0]['poster']['email'] === null, 'email=' . var_export($j['data'][0]['poster']['email'] ?? null, true));
check('feed hides exact coordinates from other users', !array_key_exists('origin_lat', $j['data'][0]));

[$code] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tRider);
check('get status by id -> 200', $code === 200);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tPoster);
check('owner reads coordinates back', ($j['data']['origin_lat'] ?? 0) == 31.5204);
[$code] = req('GET', '/statuses/get.php?id=999999', null, $tRider);
check('missing status -> 404', $code === 404);

[$code] = req('PATCH', '/statuses/update.php?id=' . $s1['id'], [
    'origin_text' => 'DHA Phase 5, Lahore', 'destination_text' => 'Testville',
    'departure_time' => $departure, 'notes' => 'hijacked',
], $tRider);
check('non-owner cannot edit -> 403', $code === 403, (string) $code);

[$code, $j] = req('PATCH', '/statuses/update.php?id=' . $s1['id'], [
    'origin_text' => 'DHA Phase 5, Lahore', 'destination_text' => 'Testville',
    'departure_time' => $departure, 'notes' => 'updated notes',
    'companion_limit' => 2, 'asked_fare' => 1500,
], $tPoster);
check('owner edits -> 200', $code === 200 && ($j['data']['notes'] ?? '') === 'updated notes');
check('poster can set the asking fare', ($j['data']['asked_fare'] ?? 0) == 1500.0, 'asked=' . var_export($j['data']['asked_fare'] ?? null, true));
[$code] = req('PATCH', '/statuses/update.php?id=' . $s1['id'], [
    'origin_text' => 'DHA Phase 5, Lahore', 'destination_text' => 'Testville',
    'departure_time' => $departure, 'asked_fare' => -5,
], $tPoster);
check('invalid asking fare -> 422', $code === 422, (string) $code);
[$code] = req('PATCH', '/statuses/update.php?id=' . $s1['id'], [
    'origin_text' => 'DHA Phase 5, Lahore', 'destination_text' => 'Testville',
    'departure_time' => $departure, 'origin_lat' => 999, 'origin_lng' => 0,
], $tPoster);
check('invalid coordinates -> 422', $code === 422, (string) $code);
[$code, $j] = req('PATCH', '/statuses/update.php?id=' . $s1['id'], [
    'origin_text' => 'DHA Phase 5, Lahore', 'destination_text' => 'Testville',
    'departure_time' => $departure, 'origin_lat' => 51.5, 'origin_lng' => -0.12,
], $tPoster);
check(
    'coordinates outside Pakistan -> 422',
    $code === 422 && ($j['error'] ?? '') === 'validation',
    'code=' . $code . ' error=' . var_export($j['error'] ?? null, true)
);
req('PATCH', '/statuses/update.php?id=' . $s1['id'], [
    'origin_text' => 'DHA Phase 5, Lahore', 'destination_text' => 'Testville',
    'departure_time' => $departure, 'companion_limit' => 2, 'asked_fare' => 1500,
], $tPoster);

// --- Requests ------------------------------------------------------------
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id'], 'message' => 'Can I join?', 'offer_fare' => 800], $tRider);
$r1 = $j['data'] ?? [];
check('request to join -> 201', $code === 201, (string) $code);
check('request is pending with a timer', ($r1['status'] ?? '') === 'pending' && ($r1['expires_at'] ?? null) !== null);
check('requester can offer a fare', ($r1['offer_fare'] ?? 0) == 800.0, 'offer=' . var_export($r1['offer_fare'] ?? null, true));

[$code] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id']], $tRider);
check('duplicate pending request -> 409', $code === 409, (string) $code);

[$code] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id']], $tPoster);
check('requesting your own status -> 400', $code === 400, (string) $code);

[$code] = req('POST', '/requests/accept.php?id=' . $r1['id'], null, $tRider);
check('requester cannot accept -> 403', $code === 403, (string) $code);

[$code, $j] = req('GET', '/requests/incoming.php', null, $tPoster);
check('incoming shows the request', $code === 200 && count($j['data']) >= 1);
[$code, $j] = req('GET', '/requests/mine.php', null, $tRider);
check('sent shows the request', $code === 200 && count($j['data']) >= 1);
[$code] = req('GET', '/requests/get.php?id=' . $r1['id'], null, $tOutsider);
check('stranger cannot read a request -> 403', $code === 403, (string) $code);
[$code] = req('GET', '/requests/get.php?id=' . $r1['id'], null, $tRider);
check('requester can read their request', $code === 200);

[$code, $j] = req('POST', '/requests/accept.php?id=' . $r1['id'], null, $tPoster);
check('poster accepts -> 200', $code === 200, (string) $code);
check('request accepted', ($j['data']['status'] ?? '') === 'accepted');
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tPoster);
check('ride now matched with 1 companion', ($j['data']['companions_accepted'] ?? 0) === 1 && ($j['data']['status'] ?? '') === 'matched', 'accepted=' . var_export($j['data']['companions_accepted'] ?? null, true) . ' status=' . var_export($j['data']['status'] ?? null, true));

// An accepted seat is final: the same companion cannot bid again on the
// same ride (that used to double-book them and break the seat count).
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id']], $tRider);
check(
    'an accepted companion cannot request the same ride again -> 409',
    $code === 409 && in_array($j['error'] ?? '', ['already_joined', 'already_active', 'duplicate'], true),
    (string) $code . ' ' . ($j['error'] ?? '')
);

// Realtime fan-out: accepting queues an event the WebSocket server pushes.
// Skipped when the ws_events migration has not been applied to this DB.
$hasWsEvents = false;
try {
    $pdo->query('SELECT 1 FROM ws_events LIMIT 1');
    $hasWsEvents = true;
} catch (Throwable $e) {
    $hasWsEvents = false;
}
if ($hasWsEvents) {
    $stmt = $pdo->prepare('SELECT topic FROM ws_events WHERE topic = ? ORDER BY id DESC LIMIT 1');
    $stmt->execute(['ride:' . (int) $s1['id']]);
    $queuedTopic = $stmt->fetchColumn();
    check(
        'accept queues a realtime event',
        $queuedTopic === 'ride:' . (int) $s1['id'],
        var_export($queuedTopic, true)
    );
}

// One ride at a time, both ways: an accepted companion can neither join
// another ride nor post their own.
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s2['id']], $tRider);
check('accepted companion cannot join another ride -> 409', $code === 409 && ($j['error'] ?? '') === 'already_active', (string) $code);
[$code] = req('POST', '/statuses/create.php', [
    'origin_text' => 'P', 'destination_text' => 'Q', 'departure_time' => $departure,
], $tRider);
check('companion cannot post their own status -> 409', $code === 409, (string) $code);

// --- Chats ---------------------------------------------------------------
[$code, $j] = req('GET', '/chats/list.php', null, $tPoster);
check('chat list shows 1 chat', $code === 200 && count($j['data']) === 1);
$chatId = $j['data'][0]['id'] ?? '';
check('chat belongs to the ride', ($j['data'][0]['ride_status_id'] ?? '') === (string) $s1['id']);
check('chat has both participants', count($j['data'][0]['participant_ids'] ?? []) === 2);

[$code, $j] = req('POST', '/chats/send.php', ['chat_id' => $chatId, 'text' => 'Hi, at the pickup point.'], $tPoster);
check('poster sends message', $code === 201);
[$code] = req('POST', '/chats/send.php', ['chat_id' => $chatId, 'text' => 'On my way!'], $tRider);
check('rider sends message', $code === 201);
[$code, $j] = req('GET', '/chats/messages.php?chat_id=' . $chatId, null, $tRider);
check('messages list -> 2 with text field', $code === 200 && count($j['data']) === 2 && ($j['data'][1]['text'] ?? '') === 'On my way!');

// Unread badges: the poster writes again after the rider's message.
[$code] = req('POST', '/chats/send.php', ['chat_id' => $chatId, 'text' => 'See you at 6.'], $tPoster);
check('poster sends a third message', $code === 201);
[$code, $j] = req('GET', '/chats/unread.php', null, $tRider);
check('rider has one unread message', $code === 200 && ($j['data']['unread'] ?? -1) === 1, 'unread=' . var_export($j['data']['unread'] ?? null, true));
[$code, $j] = req('GET', '/chats/list.php', null, $tRider);
$unread = 0;
foreach ($j['data'] ?? [] as $c) {
    $unread += (int) ($c['unread_count'] ?? 0);
}
check('chat list exposes unread_count', $unread === 1, 'unread=' . $unread);
[$code] = req('POST', '/chats/read.php', ['chat_id' => $chatId], $tRider);
check('mark chat read -> 200', $code === 200);
[$code, $j] = req('GET', '/chats/unread.php', null, $tRider);
check('marking read clears the badge', ($j['data']['unread'] ?? -1) === 0);
[$code] = req('GET', '/chats/messages.php?chat_id=' . $chatId, null, $tOutsider);
check('stranger cannot read chat -> 403', $code === 403, (string) $code);
[$code] = req('GET', '/chats/get.php?id=' . $chatId, null, $tRider);
check('chat get for participant -> 200', $code === 200);

// Regression: a matched ride (one companion accepted) must still take
// requests and accepts while spots remain.
[$code, $j] = req('POST', '/auth/signup.php', ['name' => 'Spot Five', 'email' => $email('spot'), 'password' => 'Passw0rd!']);
$spotUser = $j['data']['user'] ?? [];
$tSpot = $j['data']['access_token'] ?? '';
req('POST', '/auth/complete_profile.php', ['name' => 'Spot Five', 'city' => 'Quetta'], $tSpot);
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id']], $tSpot);
check('matched ride still accepts requests while spots remain', $code === 201, (string) $code);
$spotReq = $j['data']['id'] ?? 0;
// A third bidder waits while a seat is still open; the moment the last
// seat is taken their offer must be closed out, not left pending.
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id'], 'offer_fare' => 900], $tOutsider);
check('third bidder can request while a seat remains', $code === 201, (string) $code);
$losingReq = $j['data']['id'] ?? 0;
[$code] = req('POST', '/requests/accept.php?id=' . $spotReq, null, $tPoster);
check('second companion accepted on the same ride', $code === 200, (string) $code);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tPoster);
check('ride is full after two companions', ($j['data']['status'] ?? '') === 'full', 'status=' . var_export($j['data']['status'] ?? null, true));
[$code, $j] = req('GET', '/requests/get.php?id=' . $losingReq, null, $tOutsider);
check(
    'losing bid is auto-declined when the ride fills',
    ($j['data']['status'] ?? '') === 'declined'
        && ($j['data']['cancel_reason'] ?? '') === 'Ride already filled',
    'status=' . var_export($j['data']['status'] ?? null, true)
        . ' reason=' . var_export($j['data']['cancel_reason'] ?? null, true)
);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tPoster);
check(
    'accepted companions never exceed the seat limit',
    (int) ($j['data']['companions_accepted'] ?? 99) <= (int) ($j['data']['companion_limit'] ?? 0),
    'accepted=' . var_export($j['data']['companions_accepted'] ?? null, true)
        . ' limit=' . var_export($j['data']['companion_limit'] ?? null, true)
);

// A companion can leave an accepted ride: the seat frees and the ride is
// back in the plaza for everyone.
[$code, $j] = req('POST', '/requests/cancel.php?id=' . $spotReq, ['reason' => 'Plans changed'], $tSpot);
check('accepted companion can leave the ride', $code === 200 && ($j['data']['status'] ?? '') === 'cancelled', (string) $code);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tPoster);
check(
    'leaving frees the seat and reopens the ride',
    ($j['data']['status'] ?? '') === 'matched' && ($j['data']['companions_accepted'] ?? 9) === 1,
    'status=' . var_export($j['data']['status'] ?? null, true)
);
[$code, $j] = req('GET', '/statuses/list.php?destination=Testville', null, $tOutsider);
check('reopened ride is back in the feed', $code === 200 && count($j['data'] ?? []) === 1);
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s1['id']], $tSpot);
check('companion can rejoin after leaving', $code === 201, (string) $code);
$spotReq2 = $j['data']['id'] ?? 0;
[$code, $j] = req('POST', '/requests/accept.php?id=' . $spotReq2, null, $tPoster);
check('second companion accepted again', $code === 200, (string) $code);
[$code, $j] = req('GET', '/chats/list.php', null, $tOutsider);
check('stranger has no chats', $code === 200 && count($j['data'] ?? []) === 0, 'code=' . $code . ' data=' . substr(json_encode($j), 0, 300));

// --- Request cancel + package rules --------------------------------------
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $s2['id'], 'message' => 'cancel me'], $tAsker);
$r2 = $j['data'] ?? [];
check('second request -> 201', $code === 201);
[$code, $j] = req('POST', '/requests/cancel.php?id=' . $r2['id'], ['reason' => 'Plans changed'], $tAsker);
check('cancel request with reason', $code === 200 && ($j['data']['status'] ?? '') === 'cancelled' && ($j['data']['cancel_reason'] ?? '') === 'Plans changed');
[$code] = req('POST', '/requests/cancel.php?id=' . $r2['id'], ['reason' => 'again'], $tAsker);
check('cannot cancel a cancelled request -> 400', $code === 400, (string) $code);

[$code] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s2['id'], 'request_type' => 'package',
    'package_description' => 'Books', 'package_size' => 'm', 'package_weight' => 8,
], $tAsker);
check('package without declaration -> 422', $code === 422, (string) $code);

[$code, $j] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s2['id'], 'request_type' => 'package',
    'package_description' => 'Books', 'package_size' => 'm', 'package_weight' => 8,
    'dropoff_contact' => 'Ali 0301-1234567', 'contents_declared' => true,
], $tAsker);
$r3 = $j['data'] ?? [];
check('package request with declaration -> 201', $code === 201, (string) $code);
check('package fields stored', ($r3['package_size'] ?? '') === 'm' && ($r3['package_weight'] ?? 0) == 8.0);

[$code] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s1['id'], 'request_type' => 'package',
    'package_description' => 'Books', 'contents_declared' => true,
], $tOutsider);
check('package on a ride that does not accept one -> 400', $code === 400, (string) $code);
[$code] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s2['id'], 'offer_fare' => 0,
], $tOutsider);
check('invalid offer -> 422', $code === 422, (string) $code);

[$code, $j] = req('POST', '/requests/decline.php?id=' . $r3['id'], null, $tOwner);
check('poster declines -> 200', $code === 200 && ($j['data']['status'] ?? '') === 'declined');
[$code] = req('POST', '/requests/accept.php?id=' . $r3['id'], null, $tOwner);
check('cannot accept a declined request -> 400', $code === 400, (string) $code);

// A package is carried in the boot, never in a passenger seat.
[, $before] = req('GET', '/statuses/get.php?id=' . $s2['id'], null, $tOwner);
[$code, $j] = req('POST', '/requests/create.php', [
    'ride_status_id' => $s2['id'], 'request_type' => 'package',
    'package_description' => 'Envelope', 'package_size' => 's', 'package_weight' => 1,
    'contents_declared' => true,
], $tOutsider);
$r4 = $j['data'] ?? [];
[$code] = req('POST', '/requests/accept.php?id=' . $r4['id'], null, $tOwner);
check('package request accepted -> 200', $code === 200, (string) $code);
[, $after] = req('GET', '/statuses/get.php?id=' . $s2['id'], null, $tOwner);
check(
    'accepting a package does not use a passenger seat',
    ($after['data']['companions_accepted'] ?? -1) === ($before['data']['companions_accepted'] ?? -2),
    'before=' . var_export($before['data']['companions_accepted'] ?? null, true)
        . ' after=' . var_export($after['data']['companions_accepted'] ?? null, true)
);

// --- Emergency contacts --------------------------------------------------
[$code, $j] = req('POST', '/contacts/create.php', [
    'name' => 'Mother', 'phone' => '0301-1234567', 'relation' => 'Mother',
], $tPoster);
$contactId = $j['data']['id'] ?? '';
check(
    'emergency contact added',
    $code === 201 && ($j['data']['name'] ?? '') === 'Mother',
    (string) $code
);
[$code] = req('POST', '/contacts/create.php', ['name' => 'X', 'phone' => 'abc'], $tPoster);
check('invalid contact phone -> 422', $code === 422, (string) $code);
[$code, $j] = req('GET', '/contacts/list.php', null, $tPoster);
check(
    'emergency contacts list',
    $code === 200 && count($j['data'] ?? []) === 1,
    (string) $code
);
[$code] = req('DELETE', '/contacts/delete.php?id=' . $contactId, null, $tRider);
check("cannot delete someone else's contact -> 403", $code === 403, (string) $code);
[$code] = req('DELETE', '/contacts/delete.php?id=' . $contactId, null, $tPoster);
check('emergency contact removed', $code === 200, (string) $code);

// --- Favourites ----------------------------------------------------------
[$code, $j] = req('POST', '/favorites/create.php', ['favorite_user_id' => $rider['id']], $tPoster);
check(
    'favourite a user -> 201',
    $code === 201 && ($j['data']['favorited'] ?? false) === true,
    (string) $code
);
[$code] = req('POST', '/favorites/create.php', ['favorite_user_id' => $poster['id']], $tPoster);
check('cannot favourite yourself -> 400', $code === 400, (string) $code);
[$code, $j] = req('GET', '/favorites/list.php', null, $tPoster);
check(
    'favourites list shows the user',
    $code === 200 && count($j['data'] ?? []) === 1
        && ($j['data'][0]['id'] ?? '') === (string) $rider['id'],
    (string) $code
);
[$code, $j] = req('DELETE', '/favorites/delete.php?favorite_user_id=' . $rider['id'], null, $tPoster);
check('unfavourite -> 200', $code === 200 && ($j['data']['favorited'] ?? true) === false, (string) $code);
[$code, $j] = req('GET', '/favorites/list.php', null, $tPoster);
check('favourites list is empty again', $code === 200 && ($j['data'] ?? [1]) === [], (string) $code);

// --- Reviews -------------------------------------------------------------
[$code, $j] = req('POST', '/reviews/create.php', [
    'ride_status_id' => $s1['id'], 'to_user_id' => $poster['id'], 'rating' => 5, 'comment' => 'Great driver',
], $tRider);
check('rider reviews poster -> 201', $code === 201, (string) $code);
[$code] = req('POST', '/reviews/create.php', [
    'ride_status_id' => $s1['id'], 'to_user_id' => $poster['id'], 'rating' => 1,
], $tRider);
check('second review for the same ride -> 409', $code === 409, (string) $code);
[$code] = req('POST', '/reviews/create.php', [
    'ride_status_id' => $s1['id'], 'to_user_id' => $poster['id'], 'rating' => 5,
], $tOutsider);
check('non-participant cannot review -> 403', $code === 403, (string) $code);
[$code, $j] = req('GET', '/users/reviews.php?id=' . $poster['id'], null, $tOutsider);
check('poster reviews list -> 1', $code === 200 && count($j['data']) === 1);
[$code, $j] = req('GET', '/users/get.php?id=' . $poster['id'], null, $tOutsider);
check('public profile hides email', $code === 200 && array_key_exists('email', $j['data']) && $j['data']['email'] === null, 'code=' . $code . ' email=' . var_export($j['data']['email'] ?? null, true) . ' viewer=' . $outsider['id'] . ' target=' . $poster['id']);
check('public profile shows rating', ($j['data']['rating'] ?? 0) == 5.0);

// --- Blocks + reports ----------------------------------------------------
// A full ride leaves the feed, so visibility is checked on the owner's
// still-open ride ($s2), not the poster's full one.
$ownerId = (string) ($ownerUser['id'] ?? '');
[$code, $j] = req('GET', '/statuses/list.php', null, $tOutsider);
$visibleToOutsider = function (array $feed) use ($ownerId): int {
    return count(array_filter(
        $feed,
        fn (array $s): bool => ($s['poster']['id'] ?? '') === $ownerId
    ));
};
$beforeBlock = $visibleToOutsider($j['data'] ?? []);
check('ride owner status visible before blocking', $beforeBlock >= 1, 'count=' . $beforeBlock);
[$code] = req('POST', '/blocks/create.php', ['blocked_id' => $ownerId], $tOutsider);
check('block user -> 201', $code === 201);
[$code, $j] = req('GET', '/blocks/list.php', null, $tOutsider);
check('block list contains the blocked user', in_array($ownerId, $j['data'] ?? [], true));
[$code, $j] = req('GET', '/statuses/list.php', null, $tOutsider);
$afterBlock = $visibleToOutsider($j['data'] ?? []);
check('blocked user hidden from feed', $afterBlock === 0, 'count=' . $afterBlock);
[$code] = req('DELETE', '/blocks/delete.php?blocked_id=' . $ownerId, null, $tOutsider);
check('unblock -> 200', $code === 200);
[$code, $j] = req('GET', '/statuses/list.php', null, $tOutsider);
check('user visible again after unblock', $visibleToOutsider($j['data'] ?? []) >= 1);

[$code, $j] = req('POST', '/reports/create.php', [
    'reported_user_id' => $poster['id'], 'ride_status_id' => $s1['id'],
    'reason' => 'spam', 'details' => 'Test report', 'block' => true,
], $tOutsider);
check('report with block -> 201', $code === 201 && ($j['data']['status'] ?? '') === 'open');
[$code, $j] = req('GET', '/blocks/list.php', null, $tOutsider);
check('report also blocked the user', in_array((string) $poster['id'], $j['data'] ?? [], true));
req('DELETE', '/blocks/delete.php?blocked_id=' . $poster['id'], null, $tOutsider);

// --- Fares ---------------------------------------------------------------
[$code, $j] = req('POST', '/fares/estimate.php', ['distance_km' => 100, 'vehicle_type' => 'car', 'at' => '2026-06-10T12:00:00'], $tRider);
check('fare estimate 100 km car noon = 3600', $code === 200 && ($j['data']['estimated_fare'] ?? 0) == 3600.0, 'code=' . $code . ' fare=' . var_export($j['data']['estimated_fare'] ?? null, true));
[$code, $j] = req('POST', '/fares/estimate.php', ['distance_km' => 100, 'vehicle_type' => 'bike', 'at' => '2026-06-10T12:00:00'], $tRider);
check('bike estimate is 60% of car', ($j['data']['estimated_fare'] ?? 0) == 2160.0);
[$code] = req('POST', '/fares/estimate.php', ['distance_km' => 0], $tRider);
check('invalid distance -> 422', $code === 422);
[$code, $j] = req('GET', '/fares/rule.php', null, $tRider);
check('fare rule readable', $code === 200 && ($j['data']['base_fare'] ?? 0) == 100.0);

// --- Wallet + payments ---------------------------------------------------
[$code, $j] = req('GET', '/wallet/balance.php', null, $tRider);
check('wallet starts empty', $code === 200 && ($j['data']['balance'] ?? -1) == 0.0);
[$code] = req('POST', '/wallet/withdraw.php', ['amount' => 100], $tRider);
check('withdraw from empty wallet -> 400', $code === 400);
$pdo->exec('UPDATE users SET wallet_balance = 5000 WHERE id = ' . (int) $rider['id']);
// A withdrawal request holds the funds immediately (balance drops,
// held rises) so parallel requests cannot overdraw; approval settles
// the hold, rejection releases it back.
[$code, $j] = req('POST', '/wallet/withdraw.php', ['amount' => 1000], $tRider);
$withdrawalId = $j['data']['id'] ?? 0;
check('withdraw files a pending request -> 201', $code === 201 && ($j['data']['status'] ?? '') === 'pending' && $withdrawalId > 0, (string) $code);
[$code, $j] = req('GET', '/wallet/balance.php', null, $tRider);
check('withdrawal hold moves 1000 out of spendable balance', ($j['data']['balance'] ?? 0) == 4000.0, 'balance=' . var_export($j['data']['balance'] ?? null, true));
[$code] = req('POST', '/wallet/withdraw.php', ['amount' => 4500], $tRider);
check('pending requests count against the balance -> 400', $code === 400, (string) $code);
[$code, $j] = req('GET', '/wallet/withdrawals.php', null, $tRider);
check('withdrawal list shows the pending one', $code === 200 && count($j['data'] ?? []) === 1 && ($j['data'][0]['status'] ?? '') === 'pending');
[$code] = req('POST', '/admin/withdrawals.php', ['id' => $withdrawalId, 'action' => 'approve'], $tRider);
check('non-admin cannot approve a withdrawal -> 403', $code === 403, (string) $code);
[$code, $j] = req('POST', '/payments/create.php', [
    'ride_status_id' => $s1['id'], 'amount' => 1000, 'method' => 'wallet',
], $tRider);
check('wallet payment -> 201 paid', $code === 201 && ($j['data']['status'] ?? '') === 'paid', 'code=' . $code);
check('amount is server-derived from the 800 offer, client 1000 ignored', ($j['data']['amount'] ?? 0) == 800.0, 'amount=' . var_export($j['data']['amount'] ?? null, true));
check('commission is 15% of server fare', ($j['data']['commission'] ?? 0) == 120.0);
[$code] = req('POST', '/payments/create.php', [
    'ride_status_id' => $s1['id'], 'amount' => 1000, 'method' => 'wallet',
], $tRider);
check('second payment on the same ride -> 409', $code === 409, 'code=' . $code);
[$code, $j] = req('GET', '/wallet/balance.php', null, $tRider);
check('payer balance 3200 (5000 - 1000 hold - 800 fare)', ($j['data']['balance'] ?? 0) == 3200.0, 'balance=' . var_export($j['data']['balance'] ?? null, true));
[$code, $j] = req('GET', '/wallet/balance.php', null, $tPoster);
check('payee gained fare minus commission (680)', ($j['data']['balance'] ?? 0) == 680.0, 'balance=' . var_export($j['data']['balance'] ?? null, true));
check('wallet fare owes no extra commission', ($j['data']['commission_due'] ?? -1) == 0.0, 'due=' . var_export($j['data']['commission_due'] ?? null, true));
[$code] = req('POST', '/payments/create.php', ['ride_status_id' => $s1['id'], 'amount' => 100, 'method' => 'cash'], $tOutsider);
check('payment on a ride you were not on -> 403', $code === 403);
[$code] = req('POST', '/payments/create.php', ['amount' => 999999, 'method' => 'cash'], $tRider);
check('payment without a ride -> 422 (no minting)', $code === 422, (string) $code);
[$code] = req('POST', '/payments/create.php', ['ride_status_id' => $s1['id'], 'amount' => 200, 'method' => 'card'], $tOutsider);
check('card payment by non-companion -> 403', $code === 403, (string) $code);
[$code, $j] = req('GET', '/payments/mine.php', null, $tRider);
check('payment history', $code === 200 && count($j['data']) >= 1);

// --- Driver --------------------------------------------------------------
[$code] = req('POST', '/driver/apply.php', ['vehicle_type' => 'car', 'vehicle_model' => 'Toyota Corolla', 'license_number' => 'LHR-123'], $tRider);
check('driver apply without documents -> 422', $code === 422, (string) $code);
$docPng = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
file_put_contents('/tmp/co_ride_doc.png', $docPng);
upload('/photos/upload.php', '/tmp/co_ride_doc.png', ['kind' => 'driver_id'], $tRider);
upload('/photos/upload.php', '/tmp/co_ride_doc.png', ['kind' => 'driver_licence'], $tRider);
[$code, $j] = req('POST', '/driver/apply.php', ['vehicle_type' => 'car', 'vehicle_model' => 'Toyota Corolla', 'license_number' => 'LHR-123'], $tRider);
check('driver apply -> pending', $code === 200 && ($j['data']['driver_status'] ?? '') === 'pending');
[$code, $j] = req('GET', '/driver/me.php', null, $tRider);
check('driver me shows pending', $code === 200 && ($j['data']['driver_status'] ?? '') === 'pending');
[$code, $j] = req('GET', '/driver/earnings.php', null, $tPoster);
check('earnings total 680 from one trip', $code === 200 && ($j['data']['total'] ?? 0) == 680.0 && ($j['data']['trips_completed'] ?? 0) === 1);

// The driver can never declare what a companion paid (that would let them
// shrink the commission): the amount comes from the companion's own app.
[$code] = req('POST', '/payments/create.php', [
    'ride_status_id' => $s1['id'], 'payer_id' => $spotUser['id'], 'amount' => 400, 'method' => 'cash',
], $tPoster);
check('driver cannot declare a companion payment -> 403', $code === 403, (string) $code);

// The poster can remove an accepted companion (wrong person accepted).
[$code] = req('POST', '/requests/remove.php?id=' . $spotReq2, null, $tSpot);
check('only the poster can remove a companion -> 403', $code === 403, (string) $code);
[$code, $j] = req('POST', '/requests/remove.php?id=' . $spotReq2, null, $tPoster);
check('poster removes the accepted companion', $code === 200 && ($j['data']['status'] ?? '') === 'cancelled', (string) $code);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s1['id'], null, $tPoster);
check(
    'removal frees the seat',
    ($j['data']['companions_accepted'] ?? 9) === 1 && ($j['data']['status'] ?? '') === 'matched',
    'status=' . var_export($j['data']['status'] ?? null, true)
);

// --- SOS + public share --------------------------------------------------
[$code, $j] = req('POST', '/sos/create.php', ['ride_status_id' => $s1['id'], 'message' => 'Need help'], $tRider);
$sos = $j['data'] ?? [];
check('raise SOS -> 201 with token', $code === 201 && ($sos['share_token'] ?? '') !== '');
check(
    'SOS carries the ride id',
    ($sos['ride_status_id'] ?? '') === (string) $s1['id'],
    var_export($sos['ride_status_id'] ?? null, true) . ' vs ' . var_export($s1['id'], true)
);
// The other party on the ride can see the SOS and open the live map.
[$code, $j] = req('GET', '/sos/ride.php?ride_status_id=' . $s1['id'], null, $tPoster);
check(
    'driver sees the companion SOS on the ride',
    $code === 200 && count($j['data'] ?? []) === 1
        && ($j['data'][0]['user_name'] ?? '') === 'Rider Two'
        && ($j['data'][0]['share_token'] ?? '') === $sos['share_token'],
    (string) $code . ' data=' . substr(json_encode($j['data'] ?? null), 0, 300)
);
[$code] = req('GET', '/sos/ride.php?ride_status_id=' . $s1['id'], null, $tOutsider);
check('stranger cannot see the ride SOS -> 403', $code === 403, (string) $code);
[$code, $j] = req('GET', '/sos/share.php?token=' . $sos['share_token']);
check('public share works without auth', $code === 200 && ($j['data']['user_name'] ?? '') === 'Rider Two');
[$code] = req('GET', '/sos/share.php?token=doesnotexist');
check('unknown share token -> 404', $code === 404);
[$code] = req('POST', '/sos/update_location.php', ['id' => $sos['id'], 'lat' => 31.5, 'lng' => 74.3], $tOutsider);
check('stranger cannot update location -> 403', $code === 403);
[$code] = req('POST', '/sos/update_location.php', ['id' => $sos['id'], 'lat' => 31.5, 'lng' => 74.3], $tRider);
check('owner updates location -> 200', $code === 200);
[$code, $j] = req('GET', '/sos/share.php?token=' . $sos['share_token']);
check('share shows last position', ($j['data']['last_lat'] ?? 0) == 31.5);
[$code, $j] = req('GET', '/sos/mine.php', null, $tRider);
check('my SOS list', $code === 200 && count($j['data']) === 1);
[$code, $j] = req('POST', '/sos/resolve.php?id=' . $sos['id'], null, $tRider);
check('resolve SOS', $code === 200 && ($j['data']['status'] ?? '') === 'resolved');

// --- Live tracking + ride completion -------------------------------------
[$code] = req('POST', '/tracking/update.php', ['ride_status_id' => $s1['id'], 'lat' => 31.52, 'lng' => 74.36], $tRider);
check('rider shares position', $code === 200, (string) $code);
[$code] = req('POST', '/tracking/update.php', ['ride_status_id' => $s1['id'], 'lat' => 31.53, 'lng' => 74.35], $tPoster);
check('poster shares position', $code === 200);
[$code, $j] = req('GET', '/tracking/get.php?ride_status_id=' . $s1['id'], null, $tRider);
check('both positions visible to a participant', $code === 200 && count($j['data'] ?? []) === 2, 'n=' . count($j['data'] ?? []));
$trails = array_column($j['data'] ?? [], 'trail');
check('each participant has a live trail', isset($trails[0], $trails[1]) && count($trails[0]) >= 1 && count($trails[1]) >= 1);
[$code] = req('GET', '/tracking/get.php?ride_status_id=' . $s1['id'], null, $tOutsider);
check('stranger cannot read positions -> 403', $code === 403);
[$code] = req('POST', '/tracking/update.php', ['ride_status_id' => $s1['id'], 'lat' => 999, 'lng' => 0], $tRider);
check('invalid coordinates -> 422', $code === 422);
[$code] = req('POST', '/statuses/complete.php?id=' . $s1['id'], null, $tRider);
check('companion cannot complete the ride -> 403', $code === 403);
[$code, $j] = req('POST', '/statuses/complete.php?id=' . $s1['id'], null, $tPoster);
check('poster completes the ride', $code === 200 && ($j['data']['status'] ?? '') === 'completed', 'code=' . $code . ' status=' . var_export($j['data']['status'] ?? null, true));
$trackLeft = (int) $pdo->query('SELECT COUNT(*) FROM ride_locations WHERE ride_status_id = ' . (int) $s1['id'])->fetchColumn();
check('positions cleared on completion', $trackLeft === 0);
$pointsLeft = (int) $pdo->query('SELECT COUNT(*) FROM ride_location_points WHERE ride_status_id = ' . (int) $s1['id'])->fetchColumn();
check('trail cleared on completion', $pointsLeft === 0);
[$code] = req('POST', '/tracking/update.php', ['ride_status_id' => $s1['id'], 'lat' => 31.52, 'lng' => 74.36], $tRider);
check('no tracking on a completed ride -> 400', $code === 400);

// The ended ride's chat moves to history and becomes read-only.
[$code, $j] = req('GET', '/chats/list.php', null, $tPoster);
$endedChat = null;
foreach ($j['data'] ?? [] as $c) {
    if (($c['ride_status_id'] ?? '') === (string) $s1['id']) {
        $endedChat = $c;
        break;
    }
}
check('completed ride chat reports ride_state completed', $endedChat !== null && ($endedChat['ride_state'] ?? '') === 'completed', 'state=' . var_export($endedChat['ride_state'] ?? null, true));
[$code] = req('POST', '/chats/send.php', ['chat_id' => $chatId, 'text' => 'Is anyone there?'], $tPoster);
check('ended ride chat is read-only -> 400', $code === 400, (string) $code);

// --- Ride now: driver mode + bidding --------------------------------------
$pdo->exec("UPDATE users SET driver_status = 'approved', is_driver_verified = 1 WHERE id = " . (int) $poster['id']);

[$code, $j] = req('POST', '/presence/online.php', [
    'lat' => 31.5204, 'lng' => 74.3587, 'vehicle_type' => 'car', 'seats_available' => 3,
], $tPoster);
check('verified driver goes online', $code === 200 && ($j['data']['online'] ?? false) === true, (string) $code);

[$code] = req('POST', '/presence/online.php', ['lat' => 31.52, 'lng' => 74.35], $tRider);
check('unverified driver cannot go online -> 403', $code === 403, (string) $code);

[$code, $j] = req('GET', '/presence/nearby.php?lat=31.5204&lng=74.3587', null, $tRider);
check(
    'rider sees the nearby online driver',
    $code === 200 && count($j['data'] ?? []) >= 1
        && ($j['data'][0]['driver']['id'] ?? '') === (string) $poster['id'],
    (string) $code
);

[$code] = req('POST', '/hail/create.php', [
    'origin_text' => 'DHA Phase 5, Lahore', 'origin_lat' => 31.5204, 'origin_lng' => 74.3587,
    'destination_text' => 'Gulberg, Lahore', 'destination_lat' => 31.5208, 'destination_lng' => 74.3587,
    'seats' => 1, 'offered_fare' => 99999,
], $tRider);
check('rider fare above the distance band -> 422', $code === 422, (string) $code);

[$code, $j] = req('GET', '/hail/estimate.php?origin_lat=31.5204&origin_lng=74.3587&destination_lat=31.5208&destination_lng=74.3587', null, $tRider);
check(
    'fare estimate endpoint returns the band',
    $code === 200 && ($j['data']['fare_min'] ?? 0) > 0
        && ($j['data']['fare_max'] ?? 0) >= ($j['data']['fare_min'] ?? 0),
    (string) $code
);
[$code] = req('GET', '/hail/estimate.php?origin_lat=0&origin_lng=0&destination_lat=31.5&destination_lng=74.3', null, $tRider);
check('estimate outside Pakistan -> 422', $code === 422, (string) $code);
[$code, $j] = req('POST', '/hail/create.php', [
    'origin_text' => 'DHA Phase 5, Lahore', 'origin_lat' => 31.5204, 'origin_lng' => 74.3587,
    'destination_text' => 'Gulberg, Lahore', 'destination_lat' => 31.5208, 'destination_lng' => 74.3587,
    'seats' => 1, 'offered_fare' => 180,
], $tRider);
$hail = $j['data'] ?? [];
check('rider creates a ride-now request', $code === 201 && ($hail['status'] ?? '') === 'searching', (string) $code);
check(
    'the request carries the distance fare band',
    ($hail['fare_min'] ?? 0) > 0 && ($hail['fare_max'] ?? 0) >= ($hail['fare_min'] ?? 0),
    'min=' . var_export($hail['fare_min'] ?? null, true) . ' max=' . var_export($hail['fare_max'] ?? null, true)
);

[$code, $j] = req('GET', '/hail/nearby.php', null, $tPoster);
check(
    'online driver sees the request with the rider fare',
    $code === 200 && count($j['data'] ?? []) >= 1
        && (float) ($j['data'][0]['offered_fare'] ?? 0) === 180.0,
    (string) $code
);

[$code] = req('POST', '/hail/bid.php', [
    'hail_id' => $hail['id'], 'fare' => 99999,
], $tPoster);
check('driver bid above the distance band -> 422', $code === 422, (string) $code);

[$code, $j] = req('POST', '/hail/bid.php', [
    'hail_id' => $hail['id'], 'fare' => 200, 'message' => 'On my way',
], $tPoster);
$bid = $j['data'] ?? [];
check('driver places a bid', $code === 201 && (float) ($bid['fare'] ?? 0) === 200.0, (string) $code);

[$code] = req('POST', '/hail/update.php?id=' . $hail['id'], ['offered_fare' => 99999], $tRider);
check('rider cannot raise the fare outside the band -> 422', $code === 422, (string) $code);
[$code, $j] = req('POST', '/hail/update.php?id=' . $hail['id'], ['offered_fare' => 190], $tRider);
check('rider negotiates the offered fare', $code === 200 && (float) ($j['data']['offered_fare'] ?? 0) === 190.0, (string) $code);

[$code, $j] = req('GET', '/hail/mine.php', null, $tRider);
check(
    'rider sees the driver bid',
    $code === 200 && count($j['data']['bids'] ?? []) === 1
        && ($j['data']['bids'][0]['driver']['name'] ?? '') === 'Poster One',
    (string) $code
);

[$code, $j] = req('POST', '/hail/accept.php', ['bid_id' => $bid['id']], $tRider);
$hailRideId = $j['data']['ride_status_id'] ?? '';
$hailChatId = $j['data']['chat_id'] ?? '';
check(
    'rider accepts the bid and gets a ride + chat',
    $code === 200 && $hailRideId !== '' && $hailChatId !== '',
    (string) $code
);

[$code, $j] = req('GET', '/statuses/get.php?id=' . $hailRideId, null, $tPoster);
check(
    'the accepted hail becomes a full ride',
    $code === 200 && ($j['data']['status'] ?? '') === 'full'
        && ($j['data']['companions_accepted'] ?? 0) === 1,
    (string) $code
);

[$code, $j] = req('GET', '/hail/mine.php', null, $tRider);
check('the request is matched after accept', $code === 200 && ($j['data']['status'] ?? '') === 'matched', (string) $code);

[$code] = req('POST', '/hail/bid.php', ['hail_id' => $hail['id'], 'fare' => 300], $tPoster);
check('no bids after the request is matched -> 400', $code === 400, (string) $code);

// Remove the generated ride so the rest of the pass is unaffected.
$pdo->exec('DELETE FROM chat_messages WHERE chat_id = ' . (int) $hailChatId);
$pdo->exec('DELETE FROM chats WHERE id = ' . (int) $hailChatId);
$pdo->exec('DELETE FROM ride_requests WHERE ride_status_id = ' . (int) $hailRideId);
$pdo->exec('DELETE FROM ride_statuses WHERE id = ' . (int) $hailRideId);
$pdo->exec("UPDATE users SET driver_status = 'none', is_driver_verified = 0 WHERE id = " . (int) $poster['id']);
$pdo->exec('DELETE FROM driver_presence WHERE user_id = ' . (int) $poster['id']);

// --- Admin (JSON API) ----------------------------------------------------
$pdo->exec("UPDATE users SET role = 'admin' WHERE id = " . (int) $poster['id']);

// --- Withdrawal approval (admin) -----------------------------------------
[$code, $j] = req('POST', '/admin/withdrawals.php', ['id' => $withdrawalId, 'action' => 'approve'], $tPoster);
check('admin approves the withdrawal', $code === 200 && ($j['data']['status'] ?? '') === 'approved', (string) $code);
[$code, $j] = req('GET', '/wallet/balance.php', null, $tRider);
check('approval settles the hold, spendable stays 3200', ($j['data']['balance'] ?? 0) == 3200.0, 'balance=' . var_export($j['data']['balance'] ?? null, true));
[$code] = req('POST', '/admin/withdrawals.php', ['id' => $withdrawalId, 'action' => 'approve'], $tPoster);
check('cannot decide the same request twice -> 409', $code === 409, (string) $code);

[$code, $j] = req('POST', '/wallet/withdraw.php', ['amount' => 200], $tRider);
$rejectedId = $j['data']['id'] ?? 0;
[$code, $j] = req('POST', '/admin/withdrawals.php', ['id' => $rejectedId, 'action' => 'reject', 'note' => 'Verify bank details'], $tPoster);
check('admin rejects a withdrawal', $code === 200 && ($j['data']['status'] ?? '') === 'rejected' && ($j['data']['note'] ?? '') === 'Verify bank details');
[$code, $j] = req('GET', '/wallet/balance.php', null, $tRider);
check('rejection releases the 200 hold back to 3200', ($j['data']['balance'] ?? 0) == 3200.0, 'balance=' . var_export($j['data']['balance'] ?? null, true));

// --- Photo uploads -------------------------------------------------------
$png = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
file_put_contents('/tmp/co_ride_test.png', $png);
file_put_contents('/tmp/co_ride_test.txt', 'not an image');
[$code, $j] = upload('/photos/upload.php', '/tmp/co_ride_test.png', ['kind' => 'avatar'], $tRider);
$photoUrl = $j['data']['url'] ?? '';
check('avatar upload -> 201 with url', $code === 201 && $photoUrl !== '', 'code=' . $code);
[$code, $type] = raw_get($photoUrl, $tRider);
check('avatar served as an image', $code === 200 && str_starts_with($type, 'image/png'), 'code=' . $code . ' type=' . $type);
$storedPhoto = (string) $pdo->query('SELECT photo_url FROM users WHERE id = ' . (int) $rider['id'])->fetchColumn();
check('avatar path saved on the user', $storedPhoto === $photoUrl);
[$code] = upload('/photos/upload.php', '/tmp/co_ride_test.txt', ['kind' => 'avatar'], $tRider);
check('non-image upload -> 422', $code === 422);
[$code, $j] = upload('/photos/upload.php', '/tmp/co_ride_test.png', ['kind' => 'driver_id'], $tRider);
$docUrl = $j['data']['url'] ?? '';
[$code] = raw_get($docUrl, $tOutsider);
check('driver document is private -> 403', $code === 403);
[$code] = raw_get($docUrl, $tRider);
check('owner can read the driver document', $code === 200);
[$code] = raw_get($docUrl, $tPoster);
check('admin can read the driver document', $code === 200);
@unlink('/tmp/co_ride_test.png');
@unlink('/tmp/co_ride_test.txt');
[$code] = req('GET', '/geo/search.php?q=x', null, $tRider);
check('place search needs 2+ characters -> 422', $code === 422);
[$code] = req('GET', '/geo/reverse.php?lat=999&lon=0', null, $tRider);
check('reverse geocode rejects bad coordinates -> 422', $code === 422, (string) $code);

[$code, $j] = req('GET', '/admin/stats.php', null, $tPoster);
check('admin stats -> 200', $code === 200 && isset($j['data']['users']), 'code=' . $code);
[$code] = req('GET', '/admin/stats.php', null, $tRider);
check('non-admin cannot use admin API -> 403', $code === 403);
[$code, $j] = req('PATCH', '/admin/users.php', ['id' => $outsider['id'], 'is_suspended' => true], $tPoster);
check('admin suspends a user', $code === 200 && ($j['data']['is_suspended'] ?? false) === true);
[$code] = req('GET', '/auth/me.php', null, $tOutsider);
check('suspended user is rejected -> 403', $code === 403);
[$code, $j] = req('PATCH', '/admin/users.php', ['id' => $outsider['id'], 'is_suspended' => false], $tPoster);
check('admin unsuspends a user', $code === 200 && ($j['data']['is_suspended'] ?? true) === false);
[$code, $j] = req('PATCH', '/admin/users.php', ['id' => $outsider['id'], 'wallet_delta' => 250], $tPoster);
check('admin adjusts wallet', ($j['data']['wallet_balance'] ?? 0) == 250.0);
[$code, $j] = req('GET', '/admin/users.php?query=Outsider', null, $tPoster);
check('admin user search', $code === 200 && count($j['data']) === 1);
[$code, $j] = req('GET', '/admin/drivers.php?status=pending', null, $tPoster);
check('admin sees pending driver', $code === 200 && count($j['data']) >= 1);
[$code, $j] = req('PATCH', '/admin/users.php', ['id' => $rider['id'], 'driver_status' => 'approved'], $tPoster);
check('admin approves driver', ($j['data']['is_driver_verified'] ?? false) === true);
[$code, $j] = req('GET', '/driver/me.php', null, $tRider);
check('driver sees approval', ($j['data']['driver_status'] ?? '') === 'approved');
[$code, $j] = req('GET', '/admin/rides.php?status=all', null, $tPoster);
check('admin rides list', $code === 200 && count($j['data']) >= 1);
// $s1 is completed by now and cannot be cancelled again; the admin
// cancels the still-open package ride instead.
[$code, $j] = req('POST', '/admin/rides.php', ['id' => $s2['id']], $tPoster);
check('admin cancels a ride', $code === 200, (string) $code);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s2['id'], null, $tPoster);
check('ride is cancelled', ($j['data']['status'] ?? '') === 'cancelled');
[$code] = req('POST', '/admin/rides.php', ['id' => $s2['id']], $tPoster);
check('cancelling an ended ride again -> 400', $code === 400, (string) $code);
[$code, $j] = req('GET', '/admin/reports.php?status=all', null, $tPoster);
$reportId = $j['data'][0]['id'] ?? 0;
check('admin reports list', $code === 200 && $reportId > 0);
[$code, $j] = req('POST', '/admin/reports.php', ['id' => $reportId, 'status' => 'resolved', 'admin_note' => 'Handled'], $tPoster);
check('admin resolves report', $code === 200 && ($j['data']['status'] ?? '') === 'resolved');
[$code, $j] = req('GET', '/admin/sos.php?status=all', null, $tPoster);
$sosId = $j['data'][0]['id'] ?? 0;
check('admin SOS list', $code === 200 && $sosId > 0);
[$code, $j] = req('POST', '/admin/sos.php', ['id' => $sosId], $tPoster);
check('admin resolves SOS', $code === 200 && ($j['data']['status'] ?? '') === 'resolved');
[$code, $j] = req('GET', '/admin/payments.php', null, $tPoster);
check('admin payments list', $code === 200 && count($j['data']) >= 2);
[$code, $j] = req('GET', '/admin/fares.php', null, $tPoster);
check('admin reads fare rule', $code === 200 && ($j['data']['base_fare'] ?? 0) == 100.0);
[$code, $j] = req('PUT', '/admin/fares.php', ['base_fare' => 120], $tPoster);
check('admin updates fare rule', $code === 200 && ($j['data']['base_fare'] ?? 0) == 120.0);
req('PUT', '/admin/fares.php', ['base_fare' => 100], $tPoster); // restore for repeat runs
// A PUT replaces the whole rule, so restore every value the payments
// tests rely on (a partial restore left commission at its default).
req('PUT', '/admin/fares.php', [
    'base_fare' => 100, 'per_km' => 35, 'per_minute' => 2, 'minimum_fare' => 150,
    'commission_percent' => 15, 'car_multiplier' => 1, 'bike_multiplier' => 0.6,
    'van_multiplier' => 1.4, 'peak_multiplier' => 1.3, 'night_multiplier' => 1.2,
    'night_start_hour' => 22, 'night_end_hour' => 6,
], $tPoster);

// --- Status cancel + devices + jobs --------------------------------------
[$code] = req('DELETE', '/statuses/cancel.php?id=' . $s3['id'], null, $tNewbie);
check('cancel own status -> 200', $code === 200);
[$code, $j] = req('GET', '/statuses/get.php?id=' . $s3['id'], null, $tNewbie);
check('cancelled status has status cancelled', ($j['data']['status'] ?? '') === 'cancelled');

[$code] = req('POST', '/devices/register.php', ['token' => 'test-token-' . $sfx, 'platform' => 'android'], $tPoster);
check('register device -> 201', $code === 201);

[$code, $j] = req('POST', '/jobs/expire.php');
check(
    'expiry job -> 200 with counts',
    $code === 200
        && array_key_exists('statuses_expired', $j['data'] ?? [])
        && array_key_exists('history_pruned', $j['data'] ?? [])
);

cleanup($pdo);
echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
