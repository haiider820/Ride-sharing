<?php
/**
 * Rider accepts a driver bid. The pair becomes a normal ride: a
 * ride_status (the driver), an accepted ride_request (the rider), and a
 * chat - so live tracking, SOS, payment and completion all keep working.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$bidId = body_id($body, 'bid_id');

$bid = fetch_one('SELECT * FROM hail_bids WHERE id = ?', [$bidId]);
if ($bid === null) {
    json_error('not_found', 'Bid not found.', 404);
}
$hailId = (int) $bid['hail_id'];

$pdo = db();
$pdo->beginTransaction();
try {
    $hail = fetch_one('SELECT * FROM hail_requests WHERE id = ? FOR UPDATE', [$hailId]);
    $bid = fetch_one('SELECT * FROM hail_bids WHERE id = ? FOR UPDATE', [$bidId]);
    if ($hail === null || $bid === null) {
        $pdo->rollBack();
        json_error('not_found', 'Request not found.', 404);
    }
    if ((int) $hail['rider_id'] !== (int) $user['id']) {
        $pdo->rollBack();
        json_error('forbidden', 'Not your request.', 403);
    }
    if ($hail['status'] !== 'searching' || $bid['status'] !== 'offered'
        || strtotime((string) $hail['expires_at']) <= time()) {
        $pdo->rollBack();
        json_error('closed', 'This request was already answered.', 400);
    }

    $driverId = (int) $bid['driver_id'];
    $riderId = (int) $hail['rider_id'];
    if (blocked_pair_exists($driverId, $riderId)) {
        $pdo->rollBack();
        json_error('forbidden', 'This match is no longer available.', 403);
    }
    // Lock both user rows in id order before the one-ride-at-a-time
    // recheck: two riders accepting the same driver (or one rider
    // accepting two drivers) now serialise here, and the loser rechecks
    // against the winner's committed ride instead of double-booking.
    fetch_all(
        'SELECT id FROM users WHERE id IN (?, ?) ORDER BY id FOR UPDATE',
        [$driverId, $riderId]
    );
    if (active_participation($driverId) !== null
        || active_participation($riderId) !== null) {
        $pdo->rollBack();
        json_error('busy', 'One of you already has an active ride.', 409);
    }

    $seats = (int) $hail['seats'];
    if ($bid['fare'] !== null) {
        $acceptedFare = (float) $bid['fare'];
    } elseif ($hail['offered_fare'] !== null) {
        $acceptedFare = (float) $hail['offered_fare'];
    } else {
        $acceptedFare = null;
    }

    $presence = fetch_one('SELECT * FROM driver_presence WHERE user_id = ?', [$driverId]);
    $vehicle = $presence['vehicle_type'] ?? 'car';
    $distance = null;
    if ($hail['origin_lat'] !== null && $hail['destination_lat'] !== null) {
        $distance = distance_km(
            (float) $hail['origin_lat'],
            (float) $hail['origin_lng'],
            (float) $hail['destination_lat'],
            (float) $hail['destination_lng']
        );
    }
    $departure = date('Y-m-d H:i:s', time() + 15 * 60);
    $rideId = insert_row(
        'ride_statuses',
        [
            'user_id' => $driverId,
            'origin_text' => $hail['origin_text'],
            'origin_lat' => $hail['origin_lat'],
            'origin_lng' => $hail['origin_lng'],
            'destination_text' => $hail['destination_text'],
            'destination_lat' => $hail['destination_lat'],
            'destination_lng' => $hail['destination_lng'],
            'departure_time' => $departure,
            'trip_type' => $hail['trip_type'],
            'notes' => 'Booked through Ride now',
            'companion_limit' => $seats,
            'companions_accepted' => $seats,
            'has_vehicle' => 1,
            'fare_split' => 0,
            'asked_fare' => $acceptedFare,
            'status' => 'full',
        ] + fare_fields($distance, $vehicle, time() + 900)
    );
    $requestId = insert_row('ride_requests', [
        'ride_status_id' => $rideId,
        'requester_id' => $riderId,
        'request_type' => 'companion',
        'message' => 'Ride now booking',
        'offer_fare' => $acceptedFare,
        'seats' => $seats,
        'status' => 'accepted',
        'expires_at' => date('Y-m-d H:i:s', strtotime($departure) + 86400),
    ]);
    $chatId = insert_row('chats', [
        'ride_request_id' => $requestId,
        'user_a_id' => $driverId,
        'user_b_id' => $riderId,
    ]);
    // Conditional flips as the final claim: if either row moved under us
    // the whole transaction (ride, request, chat) rolls back.
    $claimed = q(
        "UPDATE hail_requests SET status = 'matched', driver_id = ?,
           accepted_fare = ?, ride_status_id = ?
         WHERE id = ? AND status = 'searching' AND expires_at > NOW()",
        [$driverId, $acceptedFare, $rideId, $hailId]
    );
    $bidClaimed = q(
        "UPDATE hail_bids SET status = 'accepted' WHERE id = ? AND status = 'offered'",
        [$bidId]
    );
    if ($claimed->rowCount() !== 1 || $bidClaimed->rowCount() !== 1) {
        $pdo->rollBack();
        json_error('closed', 'This request was already answered.', 400);
    }
    q(
        "UPDATE hail_bids SET status = 'declined' WHERE hail_id = ? AND id <> ? AND status = 'offered'",
        [$hailId, $bidId]
    );
    // The driver is now on a ride, not cruising.
    q('UPDATE driver_presence SET is_online = 0 WHERE user_id = ?', [$driverId]);
    $pdo->commit();
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    throw $e;
}

publish_event('public', 'hail.changed', ['hail_id' => $hailId]);
publish_event(
    'ride:' . $rideId,
    'ride.created',
    ['ride_status_id' => $rideId],
    [$driverId, $riderId]
);

json_success([
    'hail_id' => (string) $hailId,
    'ride_status_id' => (string) $rideId,
    'chat_id' => (string) $chatId,
]);
