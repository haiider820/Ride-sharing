<?php
/** Poster accepts a request: fills a spot and opens the chat. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$id = query_id();
expire_due_requests();

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
if ($request === null) {
    json_error('not_found', 'Request not found.', 404);
}
$ride = fetch_one('SELECT * FROM ride_statuses WHERE id = ?', [(int) $request['ride_status_id']]);
if ($ride === null) {
    json_error('not_found', 'Status not found.', 404);
}
if ((int) $ride['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Only the poster can answer a request.', 403);
}
if ($request['status'] !== 'pending') {
    json_error('already_answered', 'This request has already been answered.', 400);
}
if (strtotime((string) $request['expires_at']) < time()) {
    q("UPDATE ride_requests SET status = 'expired' WHERE id = ?", [$id]);
    json_error('expired', 'This request has expired.', 400);
}
// A package rides in the boot, not in a seat: it may be accepted even when
// every passenger seat is taken. A companion needs enough free seats for
// everyone they are booking for.
$isCompanion = $request['request_type'] === 'companion';
$seats = $isCompanion ? max(1, (int) $request['seats']) : 1;
$openStates = $isCompanion ? ['active', 'matched'] : ['active', 'matched', 'full'];
if (!in_array(effective_status($ride), $openStates, true)
    || ($isCompanion
        && (int) $ride['companions_accepted'] + $seats > (int) $ride['companion_limit'])) {
    json_error('closed', 'This status is no longer open.');
}

db()->beginTransaction();
$losers = [];
try {
    // Lock the ride row: two accepts arriving together (driver double-tap,
    // two admins, retried request) must never overbook the last seat.
    $ride = fetch_one(
        'SELECT * FROM ride_statuses WHERE id = ? FOR UPDATE',
        [(int) $request['ride_status_id']]
    );
    $request = fetch_one(
        'SELECT * FROM ride_requests WHERE id = ? FOR UPDATE',
        [$id]
    );
    if ($ride === null
        || $request === null
        || $request['status'] !== 'pending'
        || !in_array(effective_status($ride), $openStates, true)
        || ($isCompanion
            && (int) $ride['companions_accepted'] + $seats > (int) $ride['companion_limit'])) {
        db()->rollBack();
        json_error('closed', 'This status is no longer open.', 400);
    }
    $seats = $isCompanion ? max(1, (int) $request['seats']) : 1;
    $accepted = (int) $ride['companions_accepted'];
    if ($isCompanion) {
        $accepted += $seats;
        q(
            "UPDATE ride_statuses SET companions_accepted = ?,
             status = CASE WHEN ? >= companion_limit THEN 'full' ELSE 'matched' END
             WHERE id = ?",
            [$accepted, $accepted, (int) $ride['id']]
        );
    }
    q("UPDATE ride_requests SET status = 'accepted' WHERE id = ?", [$id]);
    // Bids that can no longer fit are closed in the same transaction
    // instead of leaving bidders on "pending" for hours: everyone when the
    // ride fills, or just the offers asking for more seats than are left.
    $remaining = max(0, (int) $ride['companion_limit'] - $accepted);
    if ($isCompanion) {
        $losers = fetch_all(
            "SELECT id, requester_id FROM ride_requests
             WHERE ride_status_id = ? AND status = 'pending' AND id <> ? AND seats > ?",
            [(int) $ride['id'], $id, $remaining]
        );
        if ($losers !== []) {
            q(
                "UPDATE ride_requests SET status = 'declined',
                 cancel_reason = CASE WHEN ? <= 0
                     THEN 'Ride already filled' ELSE 'Not enough seats left' END
                 WHERE ride_status_id = ? AND status = 'pending' AND id <> ? AND seats > ?",
                [$remaining, (int) $ride['id'], $id, $remaining]
            );
        }
    }
    $existing = fetch_one('SELECT id FROM chats WHERE ride_request_id = ?', [$id]);
    if ($existing === null) {
        $chatId = insert_row('chats', [
            'ride_request_id' => $id,
            'user_a_id' => (int) $ride['user_id'],
            'user_b_id' => (int) $request['requester_id'],
        ]);
    } else {
        $chatId = (int) $existing['id'];
    }
    db()->commit();
} catch (Throwable $e) {
    if (db()->inTransaction()) {
        db()->rollBack();
    }
    throw $e;
}

publish_event(
    'ride:' . (int) $ride['id'],
    'request.accepted',
    [
        'request_id' => $id,
        'ride_status_id' => (int) $ride['id'],
        'chat_id' => $chatId,
    ],
    [(int) $ride['user_id'], (int) $request['requester_id']]
);
// Losing bidders hear about the decline right away (their phone also polls
// as a fallback), so they can adjust their fare and send again.
foreach ($losers as $loser) {
    publish_event(
        'ride:' . (int) $ride['id'],
        'request.declined',
        [
            'request_id' => $loser['id'],
            'ride_status_id' => (int) $ride['id'],
            'reason' => $remaining <= 0 ? 'Ride already filled' : 'Not enough seats left',
        ],
        [(int) $loser['requester_id']]
    );
}

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
