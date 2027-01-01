<?php
/** Mark your own ride as completed (also stops live tracking). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$id = query_id();
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
if ($ride === null) {
    json_error('not_found', 'Ride not found.', 404);
}
if ((int) $ride['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the poster can complete this ride.', 403);
}
if (!in_array($ride['status'], ['matched', 'full'], true)) {
    json_error('validation', 'Only a matched ride can be completed.', 400);
}
// A ride never closes with an unpaid companion. Only a settled ('paid')
// payment counts: cash record and wallet transfer settle, a pending card
// intent does not - no gateway is connected, so no money moved. The
// companion can still settle by cash/wallet after a card tap (the
// pending intent does not block it). Package senders settle their
// delivery separately, so only companion requests are checked.
$unpaid = fetch_all(
    "SELECT u.name FROM ride_requests r
     JOIN users u ON u.id = r.requester_id
     WHERE r.ride_status_id = ? AND r.status = 'accepted'
       AND r.request_type = 'companion'
       AND NOT EXISTS (
         SELECT 1 FROM payments p
         WHERE p.ride_status_id = r.ride_status_id
           AND p.payer_id = r.requester_id
           AND p.status = 'paid'
       )",
    [$id]
);
if ($unpaid !== []) {
    $names = implode(', ', array_column($unpaid, 'name'));
    json_error(
        'payment_pending',
        "Payment is not settled yet ($names). The companion pays cash or wallet from their app, then you can complete the ride.",
        400
    );
}

q("UPDATE ride_statuses SET status = 'completed' WHERE id = ?", [$id]);
// The trip is over: drop the shared positions and the breadcrumb trail.
q('DELETE FROM ride_locations WHERE ride_status_id = ?', [$id]);
q('DELETE FROM ride_location_points WHERE ride_status_id = ?', [$id]);
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [$id]);
$participants = array_map(
    'intval',
    array_column(
        fetch_all(
            "SELECT requester_id FROM ride_requests WHERE ride_status_id = ? AND status = 'accepted'",
            [$id]
        ),
        'requester_id'
    )
);
$participants[] = (int) $ride['user_id'];
publish_event(
    'ride:' . $id,
    'ride.updated',
    ['ride_status_id' => $id, 'status' => 'completed'],
    $participants
);
publish_event('public', 'feed.changed', ['ride_status_id' => $id]);
json_success(ride_status_out($ride, $user, $user));
