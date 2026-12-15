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
if (!in_array(effective_status($ride), ['active', 'matched'], true)
    || (int) $ride['companions_accepted'] >= (int) $ride['companion_limit']) {
    json_error('closed', 'This status is no longer open.', 400);
}

db()->beginTransaction();
try {
    $accepted = (int) $ride['companions_accepted'] + 1;
    q(
        "UPDATE ride_statuses SET companions_accepted = ?,
         status = CASE WHEN ? >= companion_limit THEN 'full' ELSE 'matched' END
         WHERE id = ?",
        [$accepted, $accepted, (int) $ride['id']]
    );
    q("UPDATE ride_requests SET status = 'accepted' WHERE id = ?", [$id]);
    $existing = fetch_one('SELECT id FROM chats WHERE ride_request_id = ?', [$id]);
    if ($existing === null) {
        insert_row('chats', [
            'ride_request_id' => $id,
            'user_a_id' => (int) $ride['user_id'],
            'user_b_id' => (int) $request['requester_id'],
        ]);
    }
    db()->commit();
} catch (Throwable $e) {
    db()->rollBack();
    throw $e;
}

$request = fetch_one('SELECT * FROM ride_requests WHERE id = ?', [$id]);
json_success(request_payload($request, $user));
