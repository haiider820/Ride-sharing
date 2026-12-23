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
    if ($hail['status'] !== 'searching' || $bid['status'] !== 'offered') {
        $pdo->rollBack();
        json_error('closed', 'This request was already answered.', 400);
    }

    $driverId = (int) $bid['driver_id'];
    $riderId = (int) $hail['rider_id'];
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
    q(
        "UPDATE hail_requests SET status = 'matched', driver_id = ?,
           accepted_fare = ?, ride_status_id = ? WHERE id = ?",
        [$driverId, $acceptedFare, $rideId, $hailId]
    );
    q("UPDATE hail_bids SET status = 'accepted' WHERE id = ?", [$bidId]);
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
