<?php
/**
 * Creates one realistic scenario through the public HTTPS API (no direct
 * database writes): a posted ride with a companion AND a package pickup,
 * both accepted, a chat, the ride completed, a payment (so
 * commission is recorded) and two-way reviews.
 *
 * Run on the server:
 *   php /var/www/co-ride/tests/demo_scenario.php
 *
 * Prints the accounts so the same flow can be inspected in the app.
 */
declare(strict_types=1);

$BASE = getenv('API_BASE') ?: 'https://172.104.170.56:8446/api';
$CA = '/etc/ssl/certs/co-ride-selfsigned.crt';
$PASSWORD = 'Scenario123!';
$sfx = substr((string) time(), -6);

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
    return [$code, json_decode((string) $raw, true), (string) $raw];
}

function step(string $label, bool $ok, string $extra = ''): void
{
    global $fail;
    if (!$ok) {
        $fail++;
    }
    echo ($ok ? 'OK    ' : 'FAIL  ') . $label . ($extra !== '' ? "  [$extra]" : '') . "\n";
}

function signup(string $name, string $email): array
{
    global $PASSWORD;
    [$code, $j] = api('POST', '/auth/signup.php', [
        'name' => $name, 'email' => $email, 'password' => $PASSWORD,
    ]);
    step("signup $name", $code === 201, (string) $code);
    $token = $j['data']['access_token'] ?? '';
    api('POST', '/auth/complete_profile.php', ['name' => $name, 'city' => 'Lahore'], $token);
    return [$token, $j['data']['user']['id'] ?? ''];
}

// --- Three accounts --------------------------------------------------------
[$tPoster, $posterId] = signup('Ayesha Scenario', "poster$sfx@scenario.local");
[$tCompanion, $companionId] = signup('Bilal Scenario', "companion$sfx@scenario.local");
[$tSender, $senderId] = signup('Sara Scenario', "sender$sfx@scenario.local");

// --- The posted ride (accepts packages, fare split) -----------------------
$departure = date('Y-m-d\TH:i:s', time() + 3 * 3600);
[$code, $j] = api('POST', '/statuses/create.php', [
    'origin_text' => 'Gulberg, Lahore',
    'destination_text' => 'F-7, Islamabad',
    'departure_time' => $departure,
    'notes' => 'Scenario ride: one companion and one small parcel.',
    'companion_limit' => 2,
    'distance_km' => 375,
    'vehicle_type' => 'car',
    'accepts_package' => true,
    'package_terms' => 'Small sealed parcel, max 5 kg.',
    'fare_split' => true,
], $tPoster);
step('post ride with package support', $code === 201, (string) $code);
$rideId = $j['data']['id'] ?? '';
$rideFare = (float) ($j['data']['estimated_fare'] ?? 0);
echo "      ride #$rideId  fare Rs $rideFare  surge {$j['data']['surge_multiplier']}\n";

// --- Companion request -> accept -----------------------------------------
[$code, $j] = api('POST', '/requests/create.php', [
    'ride_status_id' => $rideId,
    'message' => 'Travelling to Islamabad too, can share fuel.',
], $tCompanion);
step('companion requests to join', $code === 201, (string) $code);
$companionRequest = $j['data']['id'] ?? '';
[$code, $j] = api('POST', '/requests/accept.php?id=' . $companionRequest, null, $tPoster);
step('poster accepts the companion', $code === 200 && ($j['data']['status'] ?? '') === 'accepted');

// --- Package pickup request -> accept ------------------------------------
[$code, $j] = api('POST', '/requests/create.php', [
    'ride_status_id' => $rideId,
    'request_type' => 'package',
    'package_description' => 'Books (sealed box)',
    'package_size' => 's',
    'package_weight' => 4,
    'dropoff_contact' => 'Sara Scenario',
    'contents_declared' => true,
    'message' => 'Please carry one small box.',
], $tSender);
step('package pickup requested', $code === 201, (string) $code);
$packageRequest = $j['data']['id'] ?? '';
[$code, $j] = api('POST', '/requests/accept.php?id=' . $packageRequest, null, $tPoster);
step('poster accepts the package', $code === 200 && ($j['data']['status'] ?? '') === 'accepted');

// --- Chats ---------------------------------------------------------------
[$code, $j] = api('GET', '/chats/list.php', null, $tPoster);
step('two chats exist for the poster', $code === 200 && count($j['data'] ?? []) >= 2, 'n=' . count($j['data'] ?? []));
$chatId = $j['data'][0]['id'] ?? '';
[$code] = api('POST', '/chats/send.php', ['chat_id' => $chatId, 'text' => ' Salaam! Leaving at 6 from Gulberg.'], $tPoster);
step('poster sends a chat message', $code === 201, (string) $code);

// --- Live positions, then complete ---------------------------------------
[$code] = api('POST', '/tracking/update.php', ['ride_status_id' => $rideId, 'lat' => 31.52, 'lng' => 74.35], $tPoster);
step('poster shares a position', $code === 200, (string) $code);
[$code] = api('POST', '/tracking/update.php', ['ride_status_id' => $rideId, 'lat' => 31.55, 'lng' => 74.30], $tCompanion);
step('companion shares a position', $code === 200, (string) $code);

[$code, $j] = api('POST', '/statuses/complete.php?id=' . $rideId, null, $tPoster);
step('poster completes the ride', $code === 200 && ($j['data']['status'] ?? '') === 'completed', (string) $code);

// --- Payment -> commission ----------------------------------------------
$share = round($rideFare / 2, 2); // fare split: poster + 1 companion
[$code, $j] = api('POST', '/payments/create.php', [
    'ride_status_id' => $rideId,
    'amount' => $share,
    'method' => 'cash',
], $tCompanion);
step("companion pays their split (Rs $share)", $code === 201 && ($j['data']['status'] ?? '') === 'paid', (string) $code);
echo "      commission Rs {$j['data']['commission']}  reference {$j['data']['reference']}\n";
[$code, $j] = api('GET', '/wallet/balance.php', null, $tPoster);
echo "      poster wallet now Rs {$j['data']['balance']}\n";

// --- Two-way reviews -----------------------------------------------------
[$code] = api('POST', '/reviews/create.php', [
    'ride_status_id' => $rideId, 'to_user_id' => $posterId, 'rating' => 5, 'comment' => 'Smooth ride, thanks!',
], $tCompanion);
step('companion reviews the poster', $code === 201, (string) $code);
[$code] = api('POST', '/reviews/create.php', [
    'ride_status_id' => $rideId, 'to_user_id' => $companionId, 'rating' => 5, 'comment' => 'Great company.',
], $tPoster);
step('poster reviews the companion', $code === 201, (string) $code);

echo "\nScenario accounts (password $PASSWORD):\n";
echo "  poster    poster$sfx@scenario.local\n";
echo "  companion companion$sfx@scenario.local\n";
echo "  sender    sender$sfx@scenario.local\n";
echo "  ride id   $rideId\n";
echo $fail === 0 ? "\nSCENARIO COMPLETE\n" : "\n$fail STEP(S) FAILED\n";
exit($fail === 0 ? 0 : 1);
