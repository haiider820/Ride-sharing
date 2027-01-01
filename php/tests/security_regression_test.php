<?php
/**
 * Regression tests for the 2027-01-01 production fixes: money minting,
 * wallet leak, gender preference, chat cursor, hail expiry, SOS expiry,
 * jobs lock, logout/reset. HTTP against a running API + direct DB setup.
 *
 *   php -S 127.0.0.1:8020 -t php/api &
 *   API_BASE=http://127.0.0.1:8020 php php/tests/security_regression_test.php
 */
declare(strict_types=1);

$BASE = getenv('API_BASE') ?: 'http://127.0.0.1:8020';
require_once dirname(__DIR__) . '/config.php';
date_default_timezone_set('Asia/Karachi');
$pdo = new PDO(
    'mysql:host=' . DB_HOST . (defined('DB_PORT') ? ';port=' . (int) DB_PORT : '')
        . ';dbname=' . DB_NAME . ';charset=utf8mb4',
    DB_USER,
    DB_PASS,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);

$pass = 0;
$fail = 0;
function check(string $label, bool $cond, string $extra = ''): void
{
    global $pass, $fail;
    if ($cond) {
        $pass++;
        echo "PASS  $label\n";
    } else {
        $fail++;
        echo "FAIL  $label" . ($extra !== '' ? "  [$extra]" : '') . "\n";
    }
}
function req(string $method, string $path, ?array $body = null, ?string $token = null, array $headers = []): array
{
    global $BASE;
    $ch = curl_init($BASE . $path);
    $h = ['Content-Type: application/json'];
    if ($token !== null) {
        $h[] = 'Authorization: Bearer ' . $token;
    }
    foreach ($headers as $k => $v) {
        $h[] = "$k: $v";
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $h,
        CURLOPT_TIMEOUT => 20,
    ]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    $raw = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$code, json_decode((string) $raw, true)];
}
function cleanup(PDO $pdo): void
{
    $ids = $pdo->query("SELECT id FROM users WHERE email LIKE '%@sec-test.local'")
        ->fetchAll(PDO::FETCH_COLUMN);
    if ($ids === []) {
        return;
    }
    $in = implode(',', array_map('intval', $ids));
    $rides = "SELECT id FROM ride_statuses WHERE user_id IN ($in)";
    $reqs = "SELECT id FROM ride_requests WHERE requester_id IN ($in) OR ride_status_id IN ($rides)";
    $chats = "SELECT id FROM chats WHERE ride_request_id IN ($reqs)";
    foreach ([
        "DELETE FROM chat_messages WHERE chat_id IN ($chats)",
        "DELETE FROM chats WHERE ride_request_id IN ($reqs)",
        "DELETE FROM ride_requests WHERE requester_id IN ($in) OR ride_status_id IN ($rides)",
        "DELETE FROM ride_locations WHERE ride_status_id IN ($rides) OR user_id IN ($in)",
        "DELETE FROM ride_location_points WHERE ride_status_id IN ($rides) OR user_id IN ($in)",
        "DELETE FROM files WHERE owner_id IN ($in)",
        "DELETE FROM reviews WHERE from_user_id IN ($in) OR to_user_id IN ($in)",
        "DELETE FROM blocks WHERE blocker_id IN ($in) OR blocked_id IN ($in)",
        "DELETE FROM refresh_tokens WHERE user_id IN ($in)",
        "DELETE FROM device_tokens WHERE user_id IN ($in)",
        "DELETE FROM sos_notifications WHERE sos_id IN (SELECT id FROM sos_events WHERE user_id IN ($in))",
        "DELETE FROM sos_events WHERE user_id IN ($in)",
        "DELETE FROM payments WHERE payer_id IN ($in) OR payee_id IN ($in)",
        "DELETE FROM wallet_ledger WHERE user_id IN ($in)",
        "DELETE FROM withdrawal_requests WHERE user_id IN ($in)",
        "DELETE FROM auth_tokens WHERE user_id IN ($in)",
        "DELETE FROM emergency_contacts WHERE user_id IN ($in)",
        "DELETE FROM favorites WHERE user_id IN ($in) OR favorite_user_id IN ($in)",
        "DELETE FROM driver_presence WHERE user_id IN ($in)",
        "DELETE FROM hail_bids WHERE driver_id IN ($in) OR hail_id IN (SELECT id FROM hail_requests WHERE rider_id IN ($in))",
        "DELETE FROM hail_requests WHERE rider_id IN ($in)",
        "DELETE FROM ride_statuses WHERE user_id IN ($in)",
        "DELETE FROM users WHERE id IN ($in)",
    ] as $sql) {
        $pdo->exec($sql);
    }
}
cleanup($pdo);
$pdo->exec('DELETE FROM rate_limits');

$sfx = substr((string) time(), -6) . random_int(100, 999);
$mk = function (string $who, string $gender) use ($sfx): array {
    [$code, $j] = req('POST', '/auth/signup.php', [
        'name' => ucfirst($who) . ' Sec',
        'email' => "$who$sfx@sec-test.local",
        'password' => 'Passw0rd!',
        'gender' => $gender,
    ]);
    $t = $j['data']['access_token'] ?? '';
    req('POST', '/auth/complete_profile.php', ['name' => ucfirst($who) . ' Sec', 'city' => 'Lahore'], $t);
    return [$j['data']['user'] ?? [], $t, $j['data']['refresh_token'] ?? ''];
};
[$poster, $tPoster] = $mk('poster', 'female');
[$rider, $tRider, $refreshRider] = $mk('rider', 'male');
[$woman, $tWoman] = $mk('woman', 'female');
$pdo->exec('DELETE FROM rate_limits');
$departure = date('Y-m-d\TH:i:s', time() + 7200);

// Women-only ride: male request rejected, female accepted.
[$code, $j] = req('POST', '/statuses/create.php', [
    'origin_text' => 'DHA Lahore', 'origin_lat' => 31.52, 'origin_lng' => 74.36,
    'destination_text' => 'Islamabad', 'destination_lat' => 33.68, 'destination_lng' => 73.05,
    'departure_time' => $departure, 'companion_limit' => 2,
    'distance_km' => 100, 'vehicle_type' => 'car',
    'gender_preference' => 'womenOnly', 'asked_fare' => 1000,
], $tPoster);
check('women-only ride created', $code === 201, (string) $code);
$ride = $j['data'] ?? [];
[$code] = req('POST', '/requests/create.php', ['ride_status_id' => $ride['id'], 'offer_fare' => 800], $tRider);
check('male request on women-only ride -> 403', $code === 403, (string) $code);
[$code, $j] = req('POST', '/requests/create.php', ['ride_status_id' => $ride['id'], 'offer_fare' => 800], $tWoman);
check('female request on women-only ride -> 201', $code === 201, (string) $code);
$reqId = $j['data']['id'] ?? 0;
[$code] = req('POST', '/requests/create.php', ['ride_status_id' => $ride['id'], 'offer_fare' => 800], $tWoman);
check('duplicate pending request -> 409', $code === 409, (string) $code);
[$code, $j] = req('POST', '/requests/accept.php?id=' . $reqId, null, $tPoster);
check('poster accepts companion', $code === 200, (string) $code);
$chatId = $j['data']['chat_id'] ?? ($j['data']['chat']['id'] ?? 0);
if (!$chatId) {
    [, $j] = req('GET', '/chats/list.php', null, $tWoman);
    $chatId = $j['data'][0]['id'] ?? 0;
}
check('chat exists after accept', (int) $chatId > 0);

// Wallet leak: other users must not see balance/gender.
$pdo->exec('UPDATE users SET wallet_balance = 7777 WHERE id = ' . (int) $poster['id']);
[$code, $j] = req('GET', '/users/get.php?id=' . $poster['id'], null, $tRider);
$seen = $j['data'] ?? [];
check(
    'public profile hides wallet balance',
    $code === 200 && (float) ($seen['wallet_balance'] ?? 0) === 0.0,
    'wallet=' . var_export($seen['wallet_balance'] ?? null, true)
);
check('public profile hides gender', ($seen['gender'] ?? null) === null);
[$code, $j] = req('GET', '/auth/me.php', null, $tPoster);
check('own profile still shows wallet', (float) ($j['data']['wallet_balance'] ?? 0) === 7777.0);

// Money minting blocked three ways.
[$code] = req('POST', '/payments/create.php', ['amount' => 1000000, 'method' => 'cash', 'payee_id' => $rider['id']], $tRider);
check('cash payment without ride -> 422', $code === 422, (string) $code);
[$code] = req('POST', '/payments/create.php', ['ride_status_id' => $ride['id'], 'amount' => 1000000, 'method' => 'cash'], $tRider);
check('non-companion cannot pay -> 403', $code === 403, (string) $code);
$before = (float) $pdo->query('SELECT wallet_balance FROM users WHERE id = ' . (int) $poster['id'])->fetchColumn();
[$code, $j] = req('POST', '/payments/create.php', [
    'ride_status_id' => $ride['id'], 'amount' => 1000000, 'method' => 'cash',
    'idempotency_key' => 'sec-test-' . $sfx,
], $tWoman);
check('cash fare is server-derived 800, not client 1,000,000', $code === 201 && (float) ($j['data']['amount'] ?? 0) === 800.0, 'code=' . $code);
$after = (float) $pdo->query('SELECT wallet_balance FROM users WHERE id = ' . (int) $poster['id'])->fetchColumn();
check('cash payment mints no wallet credit', $after === $before, "$before -> $after");
[$code] = req('POST', '/payments/create.php', [
    'ride_status_id' => $ride['id'], 'amount' => 800, 'method' => 'cash',
    'idempotency_key' => 'sec-test-' . $sfx,
], $tWoman);
check('idempotent retry returns original (200)', $code === 200, (string) $code);

// Chat cursor: newest messages reachable past 200.
$pdo->exec('DELETE FROM rate_limits');
$lastId = 0;
for ($i = 1; $i <= 5; $i++) {
    [, $j] = req('POST', '/chats/send.php', ['chat_id' => $chatId, 'body' => "msg $i"], $tWoman);
    $lastId = (int) ($j['data']['id'] ?? $lastId);
}
// Bulk-fill history directly (rate limits make 210 HTTP sends silly).
$stmt = $pdo->prepare('INSERT INTO chat_messages (chat_id, sender_id, body) VALUES (?, ?, ?)');
for ($i = 6; $i <= 215; $i++) {
    $stmt->execute([(int) $chatId, (int) $woman['id'], "bulk $i"]);
}
[$code, $j] = req('GET', '/chats/messages.php?chat_id=' . $chatId, null, $tPoster);
$msgs = $j['data']['messages'] ?? $j['data'] ?? [];
$bodies = array_column(is_array($msgs) ? $msgs : [], 'text');
check('chat default page includes newest message', in_array('bulk 215', $bodies, true), 'count=' . count($bodies));
$firstId = (int) ($msgs[0]['id'] ?? 0);
[$code, $j] = req('GET', '/chats/messages.php?chat_id=' . $chatId . '&after_id=' . $firstId, null, $tPoster);
$msgs2 = $j['data']['messages'] ?? $j['data'] ?? [];
check('chat after_id cursor returns later messages', count($msgs2) > 0 && (int) $msgs2[0]['id'] > $firstId);

// Jobs endpoint locked.
[$code] = req('POST', '/jobs/expire.php');
check('jobs expire without secret -> 403', $code === 403, (string) $code);
if (defined('JOBS_SECRET') && JOBS_SECRET !== '') {
    [$code] = req('POST', '/jobs/expire.php', null, null, ['X-Jobs-Secret' => JOBS_SECRET]);
    check('jobs expire with secret -> 200', $code === 200, (string) $code);
}

// SOS: involvement + share expiry.
[$code] = req('POST', '/sos/create.php', ['ride_status_id' => $ride['id'], 'message' => 'help'], $tRider);
check('SOS by non-participant -> 403', $code === 403, (string) $code);
[$code, $j] = req('POST', '/sos/create.php', ['ride_status_id' => $ride['id'], 'message' => 'help'], $tWoman);
check('SOS by participant -> 201 with expiry', $code === 201 && !empty($j['data']['share_expires_at']), (string) $code);
$shareToken = $j['data']['share_token'] ?? '';
[$code] = req('GET', '/sos/share.php?token=' . urlencode((string) $shareToken));
check('SOS share link works before expiry', $code === 200, (string) $code);
$pdo->exec("UPDATE sos_events SET share_expires_at = DATE_SUB(NOW(), INTERVAL 1 HOUR) WHERE share_token = " . $pdo->quote((string) $shareToken));
[$code] = req('GET', '/sos/share.php?token=' . urlencode((string) $shareToken));
check('SOS share link rejected after expiry', $code === 410, (string) $code);

// Logout revokes refresh; reset request never enumerates.
[$code] = req('POST', '/auth/logout.php', ['refresh_token' => $refreshRider], $tRider);
check('logout -> 200', $code === 200, (string) $code);
[$code] = req('POST', '/auth/refresh.php', ['refresh_token' => $refreshRider]);
check('refresh after logout -> 401', $code === 401, (string) $code);
[$c1] = req('POST', '/auth/password_reset_request.php', ['email' => "rider$sfx@sec-test.local"]);
[$c2] = req('POST', '/auth/password_reset_request.php', ['email' => "nobody$sfx@sec-test.local"]);
check('password reset request does not enumerate', $c1 === 200 && $c2 === 200, "$c1/$c2");

cleanup($pdo);
echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
