<?php
/** Review the other party of a ride. One review per ride per reviewer. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$rideId = body_id($body, 'ride_status_id');
$toId = body_id($body, 'to_user_id');
$rating = (int) ($body['rating'] ?? 0);
$comment = sanitise_free_text((string) ($body['comment'] ?? ''), 300);

if ($rating < 1 || $rating > 5) {
    json_error('validation', 'Rating must be 1-5.', 422);
}
if ($toId === (int) $user['id']) {
    json_error('validation', 'You cannot review yourself.', 400);
}
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$rideId]);
if ($ride === null) {
    json_error('not_found', 'Ride not found.', 404);
}
$target = fetch_one('SELECT * FROM users WHERE id = ?', [$toId]);
if ($target === null) {
    json_error('not_found', 'User not found.', 404);
}

$isPoster = (int) $ride['user_id'] === (int) $user['id'];
$isAccepted = fetch_one(
    "SELECT id FROM ride_requests
     WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
    [$rideId, (int) $user['id']]
) !== null;
if (!$isPoster && !$isAccepted) {
    json_error('forbidden', 'You were not on this ride.', 403);
}
$targetOnRide = (int) $ride['user_id'] === $toId || fetch_one(
    "SELECT id FROM ride_requests
     WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
    [$rideId, $toId]
) !== null;
if (!$targetOnRide) {
    json_error('validation', 'That user was not on this ride.', 400);
}

$existing = fetch_one(
    'SELECT id FROM reviews WHERE ride_status_id = ? AND from_user_id = ?',
    [$rideId, (int) $user['id']]
);
if ($existing !== null) {
    json_error('duplicate', 'You already reviewed this ride.', 409);
}

db()->beginTransaction();
try {
    $id = insert_row('reviews', [
        'ride_status_id' => $rideId,
        'from_user_id' => (int) $user['id'],
        'to_user_id' => $toId,
        'rating' => $rating,
        'comment' => $comment,
    ]);
    q(
        'UPDATE users SET rating_sum = rating_sum + ?, rating_count = rating_count + 1 WHERE id = ?',
        [$rating, $toId]
    );
    db()->commit();
} catch (Throwable $e) {
    db()->rollBack();
    throw $e;
}

$review = fetch_one('SELECT * FROM reviews WHERE id = ?', [$id]);
json_success(review_out($review, $user), 201);
