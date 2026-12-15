<?php
/** One chat, participants only. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$id = query_id();
$chat = fetch_one(
    'SELECT c.*, r.ride_status_id,
        s.status AS ride_status, s.departure_time AS ride_departure_time
     FROM chats c
     JOIN ride_requests r ON r.id = c.ride_request_id
     JOIN ride_statuses s ON s.id = r.ride_status_id
     WHERE c.id = ?',
    [$id]
);
if ($chat === null) {
    json_error('not_found', 'Chat not found.', 404);
}
if ((int) $chat['user_a_id'] !== (int) $user['id']
    && (int) $chat['user_b_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your chat.', 403);
}
json_success(chat_out($chat));
