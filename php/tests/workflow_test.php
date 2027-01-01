<?php
/**
 * Full workflow test through the public HTTPS API: one driver, THREE
 * companions and one package sender on a single ride.
 *
 * Covers: posting, one-ride-at-a-time, multiple requests on one ride,
 * accepting, removing a wrongly accepted companion (seat reopens),
 * package request, chats, live positions, the payment gate before
 * completion, completion, no edit/cancel afterwards, and one-review-per-
 * ride. Test accounts are removed afterwards.
 *
 * Run on the server:  php /var/www/co-ride/tests/workflow_test.php
 */
declare(strict_types=1);

$BASE = getenv('API_BASE') ?: 'https://172.104.170.56:8446/api';
$CA = '/etc/ssl/certs/co-ride-selfsigned.crt';
$PASSWORD = 'Workflow123!';
$sfx = substr((string) time(), -6) . random_int(100, 999);
$created = [];

$pass = 0;
$fail = 0;

function api(string $method, string $path, ?array $body = null, ?string $token = null): array
{
    global $BASE, $CA;
    $ch = curl_init($BASE . $path);
    $headers = ['Content-Type: application/json'];
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_TIMEOUT => 20,
    ]);
    if (str_starts_with($BASE, 'https://')) {
        curl_setopt($ch, CURLOPT_CAINFO, $CA);
    }
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    $raw = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$code, json_decode((string) $raw, true)];
}

function check(string $label, bool $ok, string $extra = ''): void
{
    global $pass, $fail;
    if ($ok) {
        $pass++;
        echo "PASS  $label\n";
    } else {
        $fail++;
        echo "FAIL  $label" . ($extra !== '' ? "  [$extra]" : '') . "\n";
    }
}

function signup(string $name, string $email): array
{
    global $PASSWORD, $created;
    [$code, $j] = api('POST', '/auth/signup.php', [
        'name' => $name, 'email' => $email, 'password' => $PASSWORD,
    ]);
    if ($code !== 201) {
        echo "FATAL signup $name: $code\n";
        exit(1);
    }
    $created[] = $email;
    $token = $j['data']['access_token'] ?? '';
    api('POST', '/auth/complete_profile.php', ['name' => $name, 'city' => 'Lahore'], $token);
    return [$token, $j['data']['user']['id'] ?? ''];
}

// --- Accounts -------------------------------------------------------------
[$tDriver, $driverId] = signup('Driver Workflow', "driver$sfx@workflow.local");
[$tC1] = signup('Companion One', "c1$sfx@workflow.local");
[$tC2, $c2Id] = signup('Companion Two', "c2$sfx@workflow.local");
[$tC3] = signup('Companion Three', "c3$sfx@workflow.local");
[$tPkg] = signup('Package Sender', "pkg$sfx@workflow.local");

// --- The ride -------------------------------------------------------------
$departure = date('Y-m-d\TH:i:s', time() + 6 * 3600);
[$code, $j] = api('POST', '/statuses/create.php', [
    'origin_text' => 'Gulberg, Lahore',
    'destination_text' => 'F-7, Islamabad',
    'departure_time' => $departure,
    'companion_limit' => 4,
    'distance_km' => 375,
    'vehicle_type' => 'car',
    'accepts_package' => true,
    'package_terms' => 'Small sealed parcel, max 5 kg.',
    'asked_fare' => 4000,
    'fare_split' => true,
], $tDriver);
check('driver posts a ride with 4 seats', $code === 201, (string) $code);
$rideId = $j['data']['id'] ?? '';
$fare = (float) ($j['data']['asked_fare'] ?? 0);
check('asking fare is stored', $fare === 4000.0, (string) $fare);

// --- Three companions ask -------------------------------------------------
$requests = [];
foreach ([['One', $tC1], ['Two', $tC2], ['Three', $tC3]] as [$label, $token]) {
    [$code, $j] = api('POST', '/requests/create.php', [
        'ride_status_id' => $rideId,
        'message' => "Companion $label joining.",
        'offer_fare' => 1200,
    ], $token);
    check("companion $label requests", $code === 201, (string) $code);
    $requests[$label] = $j['data']['id'] ?? '';
}

// One ride at a time: a companion with a pending request cannot join or
// post anything else.
[$code, $j] = api('POST', '/statuses/create.php', [
    'origin_text' => 'A', 'destination_text' => 'B', 'departure_time' => $departure,
], $tC1);
check('pending companion cannot post another ride -> 409 already_active', $code === 409 && ($j['error'] ?? '') === 'already_active', (string) $code);

// --- The driver sees ALL requests on the ride -----------------------------
[$code, $j] = api('GET', '/requests/incoming.php', null, $tDriver);
check('driver sees 3 pending requests on one ride', $code === 200 && count($j['data'] ?? []) === 3, 'n=' . count($j['data'] ?? []));

// --- Accept one, remove it, then accept the rest --------------------------
[$code, $j] = api('POST', '/requests/accept.php?id=' . $requests['One'], null, $tDriver);
check('driver accepts companion One', $code === 200 && ($j['data']['status'] ?? '') === 'accepted', (string) $code);
[$code, $j] = api('GET', '/requests/incoming.php', null, $tDriver);
$stillPending = array_filter($j['data'] ?? [], fn (array $r): bool => $r['status'] === 'pending');
check('the other two requests are still there', count($stillPending) === 2, 'n=' . count($stillPending));

[$code, $j] = api('POST', '/requests/remove.php?id=' . $requests['One'], null, $tDriver);
check('driver removes the wrongly accepted companion', $code === 200 && ($j['data']['status'] ?? '') === 'cancelled', (string) $code);
[$code, $j] = api('GET', '/statuses/get.php?id=' . $rideId, null, $tDriver);
check('removal frees the seat', ($j['data']['companions_accepted'] ?? 9) === 0 && ($j['data']['status'] ?? '') === 'active');

foreach (['Two', 'Three'] as $label) {
    [$code, $j] = api('POST', '/requests/accept.php?id=' . $requests[$label], null, $tDriver);
    check("driver accepts companion $label", $code === 200, (string) $code);
}

// --- Package sender -------------------------------------------------------
[$code, $j] = api('POST', '/requests/create.php', [
    'ride_status_id' => $rideId,
    'request_type' => 'package',
    'package_description' => 'Books (sealed box)',
    'package_size' => 's',
    'package_weight' => 4,
    'dropoff_contact' => 'Package Sender',
    'contents_declared' => true,
    'message' => 'One small box please.',
], $tPkg);
check('package request created', $code === 201, (string) $code);
$pkgRequest = $j['data']['id'] ?? '';
[$code, $j] = api('POST', '/requests/accept.php?id=' . $pkgRequest, null, $tDriver);
check('driver accepts the package', $code === 200 && ($j['data']['status'] ?? '') === 'accepted');

// --- Chats ----------------------------------------------------------------
[$code, $j] = api('GET', '/chats/list.php', null, $tDriver);
check('driver has a chat per accepted request', $code === 200 && count($j['data'] ?? []) === 4, 'n=' . count($j['data'] ?? []));

// --- Positions ------------------------------------------------------------
[$code] = api('POST', '/tracking/update.php', ['ride_status_id' => $rideId, 'lat' => 31.52, 'lng' => 74.35], $tDriver);
check('driver shares a position', $code === 200, (string) $code);
[$code] = api('POST', '/tracking/update.php', ['ride_status_id' => $rideId, 'lat' => 31.58, 'lng' => 74.30], $tC2);
check('companion shares a position', $code === 200, (string) $code);
[$code, $j] = api('GET', '/tracking/get.php?ride_status_id=' . $rideId, null, $tC3);
check('a companion sees both positions + trails', $code === 200 && count($j['data'] ?? []) === 2 && count($j['data'][0]['trail'] ?? []) >= 1, (string) $code);

// --- The driver cannot close an unpaid ride -------------------------------
[$code, $j] = api('POST', '/statuses/complete.php?id=' . $rideId, null, $tDriver);
check('completion blocked while companions have not paid', $code === 400 && ($j['error'] ?? '') === 'payment_pending', (string) $code);

// A driver can never declare what a companion paid.
[$code] = api('POST', '/payments/create.php', [
    'ride_status_id' => $rideId,
    'payer_id' => $c2Id,
    'amount' => 100,
    'method' => 'cash',
], $tDriver);
check('driver cannot write a companion payment -> 403', $code === 403, (string) $code);

// Each companion pays their offer from their own app.
foreach (['Two' => $tC2, 'Three' => $tC3] as $label => $token) {
    [$code, $j] = api('POST', '/payments/create.php', [
        'ride_status_id' => $rideId, 'amount' => 1200, 'method' => 'cash',
    ], $token);
    check("companion $label pays their fare", $code === 201, (string) $code);
}

// --- Complete, then lock ------------------------------------------------
[$code, $j] = api('POST', '/statuses/complete.php?id=' . $rideId, null, $tDriver);
check('driver completes the paid ride', $code === 200 && ($j['data']['status'] ?? '') === 'completed', (string) $code);
[$code] = api('PATCH', '/statuses/update.php?id=' . $rideId, [
    'origin_text' => 'X', 'destination_text' => 'Y', 'departure_time' => $departure,
], $tDriver);
check('no editing a completed ride -> 400', $code === 400, (string) $code);
[$code] = api('DELETE', '/statuses/cancel.php?id=' . $rideId, null, $tDriver);
check('no cancelling a completed ride -> 400', $code === 400, (string) $code);

// --- Reviews: once per ride per person -----------------------------------
[$code, $j] = api('POST', '/reviews/create.php', [
    'ride_status_id' => $rideId, 'to_user_id' => $driverId,
    'rating' => 5, 'comment' => 'Smooth ride',
], $tC2);
check('companion reviews the driver', $code === 201, (string) $code);
[$code] = api('POST', '/reviews/create.php', [
    'ride_status_id' => $rideId, 'to_user_id' => $driverId,
    'rating' => 1, 'comment' => 'again',
], $tC2);
check('second review of the same ride -> 409', $code === 409, (string) $code);
[$code, $j] = api('GET', '/users/reviews.php?id=' . $driverId, null, $tC2);
check('review lists the reviewer name', $code === 200 && ($j['data'][0]['reviewer']['name'] ?? '') === 'Companion Two', (string) $code);

// --- History visibility ------------------------------------------------
[$code, $j] = api('GET', '/requests/mine.php', null, $tC2);
$joined = array_filter($j['data'] ?? [], fn (array $r): bool => (string) $r['ride_status_id'] === (string) $rideId);
check('companion history shows the joined ride', $code === 200 && count($joined) === 1);

// --- Cleanup ------------------------------------------------------------
require_once dirname(__DIR__) . '/config.php';
date_default_timezone_set('Asia/Karachi');
$pdo = new PDO(
    'mysql:host=' . DB_HOST . (defined('DB_PORT') ? ';port=' . (int) DB_PORT : '') . ';dbname=' . DB_NAME . ';charset=utf8mb4',
    DB_USER,
    DB_PASS,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);
$in = implode(',', array_map(fn (string $e): string => $pdo->quote($e), $created));
$ids = $pdo->query("SELECT id FROM users WHERE email IN ($in)")->fetchAll(PDO::FETCH_COLUMN);
if ($ids !== []) {
    $uid = implode(',', array_map('intval', $ids));
    $rides = "SELECT id FROM ride_statuses WHERE user_id IN ($uid)";
    $reqs = "SELECT id FROM ride_requests WHERE requester_id IN ($uid) OR ride_status_id IN ($rides)";
    $chats = "SELECT id FROM chats WHERE ride_request_id IN ($reqs)";
    $pdo->exec("DELETE FROM chat_messages WHERE chat_id IN ($chats)");
    $pdo->exec("DELETE FROM chats WHERE ride_request_id IN ($reqs)");
    $pdo->exec("DELETE FROM ride_requests WHERE requester_id IN ($uid) OR ride_status_id IN ($rides)");
    $pdo->exec("DELETE FROM ride_locations WHERE ride_status_id IN ($rides) OR user_id IN ($uid)");
    $pdo->exec("DELETE FROM ride_location_points WHERE ride_status_id IN ($rides) OR user_id IN ($uid)");
    $pdo->exec("DELETE FROM payments WHERE payer_id IN ($uid) OR payee_id IN ($uid)");
    $pdo->exec("DELETE FROM withdrawal_requests WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM reviews WHERE from_user_id IN ($uid) OR to_user_id IN ($uid) OR ride_status_id IN ($rides)");
    $pdo->exec("DELETE FROM sos_notifications WHERE sos_id IN (SELECT id FROM sos_events WHERE user_id IN ($uid))");
    $pdo->exec("DELETE FROM sos_events WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM wallet_ledger WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM auth_tokens WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM emergency_contacts WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM favorites WHERE user_id IN ($uid) OR favorite_user_id IN ($uid)");
    $pdo->exec("DELETE FROM driver_presence WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM hail_bids WHERE driver_id IN ($uid) OR hail_id IN (SELECT id FROM hail_requests WHERE rider_id IN ($uid))");
    $pdo->exec("DELETE FROM hail_requests WHERE rider_id IN ($uid)");
    $pdo->exec("DELETE FROM files WHERE owner_id IN ($uid)");
    $pdo->exec("DELETE FROM device_tokens WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM refresh_tokens WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM ride_statuses WHERE user_id IN ($uid)");
    $pdo->exec("DELETE FROM users WHERE id IN ($uid)");
}
echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
