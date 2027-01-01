<?php
/**
 * Shared ride/request/chat/review logic and the JSON shapes the Flutter
 * app reads. Field names mirror the app's mappers exactly.
 */
declare(strict_types=1);

require_once __DIR__ . '/../db.php';
require_once __DIR__ . '/auth.php';

/** Lazy status expiry: a live status past its departure is expired. */
function effective_status(array $s): string
{
    $status = (string) $s['status'];
    if (in_array($status, ['active', 'matched'], true)
        && strtotime((string) $s['departure_time']) <= time()) {
        return 'expired';
    }
    return $status;
}

/**
 * Columns public_user() reads. List endpoints JOIN users and alias these
 * with a pu_ prefix, so a whole page serialises from ONE query instead of
 * one poster/requester/driver query per row (the old feed N+1).
 */
const PUBLIC_USER_COLUMNS = [
    'id', 'name', 'photo_url', 'email', 'city', 'bio', 'gender',
    'is_verified', 'rating_sum', 'rating_count', 'trip_count', 'role',
    'is_suspended', 'is_driver_verified', 'driver_status', 'late_cancels',
    'vehicle_type', 'vehicle_model', 'licence_number', 'id_doc_url',
    'licence_doc_url', 'wallet_balance', 'created_at',
];

/** SELECT fragment: "<alias>.id AS pu_id, <alias>.name AS pu_name, ...". */
function joined_user_select(string $alias): string
{
    return implode(', ', array_map(
        fn (string $c): string => "$alias.$c AS pu_$c",
        PUBLIC_USER_COLUMNS
    ));
}

/** The pu_-prefixed user columns of a joined row as a user array, or null. */
function joined_user(array $row): ?array
{
    if (!isset($row['pu_id'])) {
        return null;
    }
    $user = [];
    foreach (PUBLIC_USER_COLUMNS as $c) {
        $user[$c] = $row['pu_' . $c] ?? null;
    }
    return $user;
}

/** Attach an already-loaded user row as pu_ columns (saves a re-fetch). */
function with_joined_user(array $row, array $user): array
{
    foreach (PUBLIC_USER_COLUMNS as $c) {
        $row['pu_' . $c] = $user[$c] ?? null;
    }
    return $row;
}

function ride_status_out(array $s, ?array $poster, ?array $viewer = null): array
{
    $tags = ($s['tags'] ?? '') !== '' ? explode(',', (string) $s['tags']) : [];
    $distance = $s['distance_km'] ?? null;
    $fare = $s['estimated_fare'] ?? null;
    $surge = $s['surge_multiplier'] ?? null;
    $out = [
        'id' => (string) $s['id'],
        'user_id' => (string) $s['user_id'],
        'origin_text' => $s['origin_text'],
        'destination_text' => $s['destination_text'],
        'departure_time' => $s['departure_time'],
        'return_time' => $s['return_time'] ?? null,
        'trip_type' => $s['trip_type'] ?? 'one_way',
        'notes' => $s['notes'] ?? '',
        'companion_limit' => (int) $s['companion_limit'],
        'companions_accepted' => (int) $s['companions_accepted'],
        'spots_left' => max(0, (int) $s['companion_limit'] - (int) $s['companions_accepted']),
        'gender_preference' => $s['gender_preference'],
        'has_vehicle' => (bool) (int) $s['has_vehicle'],
        'vehicle_details' => $s['vehicle_details'],
        'fare_split' => (bool) (int) $s['fare_split'],
        'accepts_package' => (bool) (int) $s['accepts_package'],
        'package_terms' => $s['package_terms'] ?? '',
        'post_type' => $s['post_type'] ?? 'rideShare',
        'tags' => $tags,
        'status' => effective_status($s),
        'distance_km' => $distance !== null ? (float) $distance : null,
        'vehicle_type' => $s['vehicle_type'] ?? 'car',
        'estimated_fare' => $fare !== null ? (float) $fare : null,
        'asked_fare' => ($s['asked_fare'] ?? null) !== null ? (float) $s['asked_fare'] : null,
        'surge_multiplier' => $surge !== null ? (float) $surge : 1.0,
        'created_at' => $s['created_at'],
        'poster' => $poster !== null ? public_user($poster, $viewer) : null,
    ];

    // Exact coordinates stay private: only the owner (or an admin) gets
    // them back; everyone else sees the general area text.
    $isOwner = $poster !== null && $viewer !== null
        && (int) $poster['id'] === (int) $viewer['id'];
    $isAdmin = $viewer !== null && ($viewer['role'] ?? '') === 'admin';
    if ($isOwner || $isAdmin) {
        $out['origin_lat'] = $s['origin_lat'] !== null ? (float) $s['origin_lat'] : null;
        $out['origin_lng'] = $s['origin_lng'] !== null ? (float) $s['origin_lng'] : null;
        $out['destination_lat'] = $s['destination_lat'] !== null ? (float) $s['destination_lat'] : null;
        $out['destination_lng'] = $s['destination_lng'] !== null ? (float) $s['destination_lng'] : null;
    }
    return $out;
}

function ride_request_out(
    array $r,
    ?array $requester,
    ?array $ride,
    ?array $viewer = null
): array {
    return [
        'id' => (string) $r['id'],
        'ride_status_id' => (string) $r['ride_status_id'],
        'requester_id' => (string) $r['requester_id'],
        'message' => $r['message'] ?? '',
        'request_type' => $r['request_type'],
        'package_description' => $r['package_description'],
        'package_size' => $r['package_size'],
        'package_weight' => $r['package_weight'] !== null
            ? (float) $r['package_weight']
            : null,
        'dropoff_contact' => $r['dropoff_contact'],
        'offer_fare' => ($r['offer_fare'] ?? null) !== null ? (float) $r['offer_fare'] : null,
        'seats' => (int) ($r['seats'] ?? 1),
        // A pending request past its timer reads as expired even before
        // the expiry job sweeps it, so read paths need no expiry UPDATE.
        'status' => $r['status'] === 'pending'
            && isset($r['expires_at'])
            && strtotime((string) $r['expires_at']) <= time()
            ? 'expired'
            : $r['status'],
        'expires_at' => $r['expires_at'],
        'cancel_reason' => $r['cancel_reason'],
        'created_at' => $r['created_at'],
        'requester' => $requester !== null ? public_user($requester, $viewer) : null,
        'ride_status' => $ride !== null ? ride_status_out($ride, null) : null,
    ];
}

/** Full request JSON with its requester and ride loaded. */
function request_payload(array $r, ?array $viewer = null): array
{
    $requester = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $r['requester_id']]);
    $ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [(int) $r['ride_status_id']]);
    return ride_request_out($r, $requester, $ride, $viewer);
}

/**
 * Batch version of request_payload() for list endpoints: all requesters
 * and rides for the page load in two IN (...) queries, however many rows
 * the page has. Payload is identical to mapping request_payload().
 *
 * @param array<int,array> $rows
 * @return array<int,array>
 */
function request_payloads(array $rows, ?array $viewer = null): array
{
    if ($rows === []) {
        return [];
    }
    $userIds = array_values(array_unique(array_map(
        fn (array $r): int => (int) $r['requester_id'],
        $rows
    )));
    $rideIds = array_values(array_unique(array_map(
        fn (array $r): int => (int) $r['ride_status_id'],
        $rows
    )));
    $users = [];
    foreach (fetch_all(
        'SELECT * FROM users WHERE id IN ('
        . implode(',', array_fill(0, count($userIds), '?')) . ')',
        $userIds
    ) as $u) {
        $users[(int) $u['id']] = $u;
    }
    $rides = [];
    foreach (fetch_all(
        'SELECT * FROM ride_statuses WHERE id IN ('
        . implode(',', array_fill(0, count($rideIds), '?')) . ')',
        $rideIds
    ) as $s) {
        $rides[(int) $s['id']] = $s;
    }
    return array_map(
        fn (array $r): array => ride_request_out(
            $r,
            $users[(int) $r['requester_id']] ?? null,
            $rides[(int) $r['ride_status_id']] ?? null,
            $viewer
        ),
        $rows
    );
}

/** Chat JSON: the app needs the ride it belongs to and both participants. */
function chat_out(array $c): array{
    // The ride state lets the app keep active chats separate from the
    // history of ended rides (and make ended chats read-only).
    $rideState = isset($c['ride_status'])
        ? effective_status([
            'status' => $c['ride_status'],
            'departure_time' => $c['ride_departure_time'] ?? null,
        ])
        : 'active';
    return [
        'id' => (string) $c['id'],
        'ride_status_id' => (string) $c['ride_status_id'],
        'participant_ids' => [(string) $c['user_a_id'], (string) $c['user_b_id']],
        'unread_count' => (int) ($c['unread_count'] ?? 0),
        'ride_state' => $rideState,
    ];
}

function message_out(array $m): array
{
    return [
        'id' => (string) $m['id'],
        'sender_id' => (string) $m['sender_id'],
        'text' => $m['body'],
        'created_at' => $m['created_at'],
    ];
}

function review_out(array $r, ?array $reviewer = null): array
{
    return [
        'id' => (string) $r['id'],
        'ride_status_id' => (string) $r['ride_status_id'],
        'from_user_id' => (string) $r['from_user_id'],
        'to_user_id' => (string) $r['to_user_id'],
        'rating' => (int) $r['rating'],
        'comment' => $r['comment'] ?? '',
        'created_at' => $r['created_at'],
        // Who wrote it, so the app can show a name and a picture.
        'reviewer' => $reviewer !== null ? public_user($reviewer, null) : null,
    ];
}

function report_out(array $r): array
{
    return [
        'id' => (string) $r['id'],
        'reporter_id' => (string) $r['reporter_id'],
        'reported_user_id' => (string) $r['reported_user_id'],
        'ride_status_id' => $r['ride_status_id'] !== null ? (string) $r['ride_status_id'] : null,
        'reason' => $r['reason'],
        'details' => $r['details'] ?? '',
        'status' => $r['status'],
        'admin_note' => $r['admin_note'] ?? '',
        'created_at' => $r['created_at'],
    ];
}

/** Pending requests past their timer become expired. */
function expire_due_requests(): void
{
    q("UPDATE ride_requests SET status = 'expired'
       WHERE status = 'pending' AND expires_at < NOW()");
}

/**
 * Live statuses past their departure become expired - except rides that
 * already have companions on board. Those belong to the driver to close
 * (the app prompts complete / cancel), with a day's grace before the
 * system expires them anyway.
 */
function expire_due_statuses(): void
{
    q("UPDATE ride_statuses SET status = 'expired'
       WHERE status = 'active' AND departure_time < NOW()");
    q("UPDATE ride_statuses SET status = 'expired'
       WHERE status IN ('matched', 'full')
         AND departure_time < DATE_SUB(NOW(), INTERVAL 24 HOUR)");
}

/** How many days an ended ride, request or chat stays in the app history. */
const HISTORY_DAYS = 7;

/**
 * One ride at a time: an active posted ride, or a pending/accepted
 * companion request, blocks posting or joining anything else. Returns the
 * reason when blocked, null when free.
 */
function active_participation(int $userId): ?string
{
    $posted = fetch_one(
        "SELECT id FROM ride_statuses
         WHERE user_id = ? AND status IN ('active','matched','full')
           AND departure_time > NOW() LIMIT 1",
        [$userId]
    );
    if ($posted !== null) {
        return 'You already have an active ride. Complete or cancel it before posting another.';
    }
    $joined = fetch_one(
        "SELECT r.id FROM ride_requests r
         JOIN ride_statuses s ON s.id = r.ride_status_id
         WHERE r.requester_id = ? AND r.status IN ('pending','accepted')
           AND (r.status = 'accepted' OR r.expires_at > NOW())
           AND s.status IN ('active','matched','full')
           AND s.departure_time > NOW() LIMIT 1",
        [$userId]
    );
    if ($joined !== null) {
        return 'You already have a pending or accepted request. Finish it before joining or posting another ride.';
    }
    return null;
}

/** True when either user blocked the other. */
function blocked_pair_exists(int $a, int $b): bool
{
    return fetch_one(
        'SELECT 1 FROM blocks
         WHERE (blocker_id = ? AND blocked_id = ?)
            OR (blocker_id = ? AND blocked_id = ?)
         LIMIT 1',
        [$a, $b, $b, $a]
    ) !== null;
}

/**
 * Validate a status create/update body and return the column values.
 * The app always sends the whole status on update, so both endpoints
 * share the same rules.
 */
function ride_status_input(array $body): array
{
    $origin = sanitise_free_text((string) ($body['origin_text'] ?? ''), 80);
    $destination = sanitise_free_text((string) ($body['destination_text'] ?? ''), 80);
    if ($origin === '') {
        json_error('validation', 'Origin is required.', 422);
    }
    if ($destination === '') {
        json_error('validation', 'Destination is required.', 422);
    }

    $departure = parse_datetime(isset($body['departure_time']) ? (string) $body['departure_time'] : null);
    if ($departure === null) {
        json_error('validation', 'Departure time is required.', 422);
    }
    $now = new DateTimeImmutable();
    if ($departure <= $now) {
        json_error('validation', 'Departure must be in the future.', 422);
    }
    if ($departure > $now->modify('+30 days')) {
        json_error('validation', 'Departure must be within 30 days.', 422);
    }

    $limit = (int) ($body['companion_limit'] ?? 1);
    if ($limit < 1 || $limit > 6) {
        json_error('validation', 'Companions must be between 1 and 6.', 422);
    }

    // One-way or round trip. A return leg must be after departure and
    // within the same 30-day window.
    $tripType = (string) ($body['trip_type'] ?? 'one_way');
    if (!in_array($tripType, ['one_way', 'two_way'], true)) {
        json_error('validation', 'Invalid trip type.', 422);
    }
    $returnTime = null;
    if ($tripType === 'two_way') {
        $returnTime = parse_datetime(isset($body['return_time']) ? (string) $body['return_time'] : null);
        if ($returnTime === null) {
            json_error('validation', 'Return time is required for a round trip.', 422);
        }
        if ($returnTime <= $departure) {
            json_error('validation', 'Return time must be after departure.', 422);
        }
        if ($returnTime > $now->modify('+30 days')) {
            json_error('validation', 'Return time must be within 30 days.', 422);
        }
    }
    $gender = (string) ($body['gender_preference'] ?? 'any');
    if (!in_array($gender, ['any', 'womenOnly', 'menOnly'], true)) {
        json_error('validation', 'Invalid gender preference.', 422);
    }
    $vehicleType = (string) ($body['vehicle_type'] ?? 'car');
    if (!in_array($vehicleType, ['car', 'bike', 'van'], true)) {
        json_error('validation', 'Invalid vehicle type.', 422);
    }
    $distance = $body['distance_km'] ?? null;
    if ($distance !== null) {
        $distance = (float) $distance;
        if ($distance <= 0 || $distance > 2000) {
            json_error('validation', 'Distance must be between 0 and 2000 km.', 422);
        }
    }
    $tags = [];
    foreach (array_slice((array) ($body['tags'] ?? []), 0, 10) as $tag) {
        $clean = sanitise_free_text((string) $tag, 30);
        if ($clean !== '') {
            $tags[] = $clean;
        }
    }

    $asked = $body['asked_fare'] ?? null;
    if ($asked !== null && $asked !== '') {
        $asked = round((float) $asked, 2);
        if ($asked <= 0 || $asked > 1_000_000) {
            json_error('validation', 'Fare must be between 1 and 1,000,000.', 422);
        }
    } else {
        $asked = null;
    }

    // Optional point for a place: both coordinates or neither.
    $coordinates = static function (array $body, string $latKey, string $lngKey): array {
        $lat = $body[$latKey] ?? null;
        $lng = $body[$lngKey] ?? null;
        if ($lat === null && $lng === null) {
            return [];
        }
        if ($lat === null || $lng === null) {
            json_error('validation', 'Both latitude and longitude are required.', 422);
        }
        $lat = (float) $lat;
        $lng = (float) $lng;
        if ($lat < -90 || $lat > 90 || $lng < -180 || $lng > 180) {
            json_error('validation', 'Invalid coordinates.', 422);
        }
        require_pakistan($lat, $lng);
        return [$latKey => $lat, $lngKey => $lng];
    };
    $points = $coordinates($body, 'origin_lat', 'origin_lng')
        + $coordinates($body, 'destination_lat', 'destination_lng');

    $data = [
        'origin_text' => $origin,
        'destination_text' => $destination,
        'departure_time' => $departure->format('Y-m-d H:i:s'),
        'return_time' => $returnTime?->format('Y-m-d H:i:s'),
        'trip_type' => $tripType,
        'notes' => sanitise_free_text((string) ($body['notes'] ?? ''), 300),
        'companion_limit' => $limit,
        'gender_preference' => $gender,
        'has_vehicle' => !empty($body['has_vehicle']) ? 1 : 0,
        'vehicle_details' => sanitise_free_text((string) ($body['vehicle_details'] ?? ''), 100) ?: null,
        'fare_split' => !empty($body['fare_split']) ? 1 : 0,
        'accepts_package' => !empty($body['accepts_package']) ? 1 : 0,
        'package_terms' => sanitise_free_text((string) ($body['package_terms'] ?? ''), 200),
        'tags' => implode(',', $tags),
        'vehicle_type' => $vehicleType,
        'asked_fare' => $asked,
    ];
    return $data + $points + fare_fields($distance, $vehicleType, $departure->getTimestamp());
}
