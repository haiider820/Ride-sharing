<?php
/** Request to join (or send a package on) a status. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
require_complete_profile($user);
rate_limit('request_create:' . $user['id'], 5, 3600);

$body = request_body();
$statusId = body_id($body, 'ride_status_id');
$status = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$statusId]);
if ($status === null) {
    json_error('not_found', 'Status not found.', 404);
}
if ((int) $status['user_id'] === (int) $user['id']) {
    json_error('validation', 'You cannot request your own status.', 400);
}
$type = (string) ($body['request_type'] ?? 'companion');
if (!in_array($type, ['companion', 'package'], true)) {
    json_error('validation', 'Invalid request type.', 422);
}
// Gender preference is a safety promise, enforced here on the server,
// not just shown in the app: a womenOnly ride takes female companions,
// a menOnly ride male ones. A requester with no/other gender on record
// cannot join a restricted ride (set gender in the profile first).
// Package requests are exempt: a parcel has no gender and its sender
// does not travel, so the poster's preference is about who sits in the
// car, not who hands over a box.
if ($type === 'companion') {
    $preference = (string) ($status['gender_preference'] ?? 'any');
    $required = ['womenOnly' => 'female', 'menOnly' => 'male'][$preference] ?? null;
    if ($required !== null && ($user['gender'] ?? null) !== $required) {
        json_error(
            'gender_preference',
            $preference === 'womenOnly'
                ? 'This ride is for women only.'
                : 'This ride is for men only.',
            403
        );
    }
}
// A package goes in the boot, so it does not need a free passenger seat;
// only a companion does.
$openStates = $type === 'package' ? ['active', 'matched', 'full'] : ['active', 'matched'];
if (!in_array(effective_status($status), $openStates, true)
    || ($type === 'companion'
        && (int) $status['companions_accepted'] >= (int) $status['companion_limit'])) {
    json_error('closed', 'This status is no longer open.', 400);
}
if (blocked_pair_exists((int) $user['id'], (int) $status['user_id'])) {
    json_error('forbidden', 'You cannot request this status.', 403);
}
$duplicate = fetch_one(
    "SELECT id FROM ride_requests
     WHERE ride_status_id = ? AND requester_id = ? AND status = 'pending'",
    [$statusId, (int) $user['id']]
);
if ($duplicate !== null) {
    json_error('duplicate', 'You already have a pending request for this ride.', 409);
}
// An accepted seat is final: never let the same companion bid again on the
// same ride (which would double-book them and confuse the seat count).
$alreadyAccepted = fetch_one(
    "SELECT id FROM ride_requests
     WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
    [$statusId, (int) $user['id']]
);
if ($alreadyAccepted !== null) {
    json_error('already_joined', 'You are already on this ride.', 409);
}
// One ride at a time: an active ride or request elsewhere blocks joining.
if (($blocked = active_participation((int) $user['id'])) !== null) {
    json_error('already_active', $blocked, 409);
}

$expiresAt = min(strtotime('+24 hours'), strtotime((string) $status['departure_time']));
$offer = $body['offer_fare'] ?? null;
if ($offer !== null && $offer !== '') {
    $offer = round((float) $offer, 2);
    if ($offer <= 0 || $offer > 1_000_000) {
        json_error('validation', 'Offer must be between 1 and 1,000,000.', 422);
    }
} else {
    $offer = null;
}
$data = [
    'ride_status_id' => $statusId,
    'requester_id' => (int) $user['id'],
    'request_type' => $type,
    'message' => sanitise_free_text((string) ($body['message'] ?? ''), 300),
    'offer_fare' => $offer,
    'seats' => 1,
    'expires_at' => date('Y-m-d H:i:s', $expiresAt),
];

// How many seats this companion wants. The poster's seat count is the
// hard cap here; accept re-checks what is actually left.
if ($type === 'companion') {
    $seats = (int) ($body['seats'] ?? 1);
    if ($seats < 1 || $seats > (int) $status['companion_limit']) {
        json_error(
            'validation',
            'Seats must be between 1 and ' . (int) $status['companion_limit'] . '.',
            422
        );
    }
    $data['seats'] = $seats;
}

if ($type === 'package') {
    if (!(int) $status['accepts_package']) {
        json_error('validation', 'This ride does not accept packages.', 400);
    }
    if (empty($body['contents_declared'])) {
        json_error('validation', 'Confirm the package declaration first.', 422);
    }
    $description = sanitise_free_text((string) ($body['package_description'] ?? ''), 200);
    if ($description === '') {
        json_error('validation', 'Describe the package.', 422);
    }
    $size = (string) ($body['package_size'] ?? 'm');
    if (!in_array($size, ['s', 'm', 'l'], true)) {
        json_error('validation', 'Invalid package size.', 422);
    }
    $weight = $body['package_weight'] ?? null;
    if ($weight !== null) {
        $weight = (float) $weight;
        if ($weight < 0.1 || $weight > 30) {
            json_error('validation', 'Package weight must be 0.1-30 kg.', 422);
        }
    }
    $data['package_description'] = $description;
    $data['package_size'] = $size;
    $data['package_weight'] = $weight;
    $data['dropoff_contact'] = sanitise_free_text((string) ($body['dropoff_contact'] ?? ''), 60) ?: null;
}

try {
    $id = insert_row('ride_requests', $data);
} catch (PDOException $e) {
    // uq_req_pending_pair: a parallel duplicate lost the race.
    if ((string) $e->getCode() === '23000') {
        json_error('duplicate', 'You already have a pending request for this ride.', 409);
    }
    throw $e;
}
publish_event(
    'ride:' . $statusId,
    'request.created',
    ['request_id' => $id, 'ride_status_id' => $statusId],
    [(int) $status['user_id']]
);
$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user), 201);
