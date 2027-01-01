<?php
/** Send a message in a chat. Participants only. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
rate_limit('chat_send:' . $user['id'], 60, 3600);

$body = request_body();
$id = body_id($body, 'chat_id');
$text = sanitise_free_text((string) ($body['text'] ?? ''), 1000);
if ($text === '') {
    json_error('validation', 'Message text is required.', 422);
}

$chat = fetch_one('SELECT * FROM chats WHERE id = ?', [$id]);
if ($chat === null) {
    json_error('not_found', 'Chat not found.', 404);
}
if ((int) $chat['user_a_id'] !== (int) $user['id']
    && (int) $chat['user_b_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your chat.', 403);
}
// A block stops the existing chat too, in either direction.
$otherId = (int) $chat['user_a_id'] === (int) $user['id']
    ? (int) $chat['user_b_id']
    : (int) $chat['user_a_id'];
if (blocked_pair_exists((int) $user['id'], $otherId)) {
    json_error('forbidden', 'You cannot message this person.', 403);
}

// Ended rides move their chat to history: it stays readable, not writable.
$ride = fetch_one(
    'SELECT s.status, s.departure_time FROM ride_statuses s
     JOIN ride_requests r ON r.ride_status_id = s.id
     WHERE r.id = ?',
    [(int) $chat['ride_request_id']]
);
if ($ride !== null
    && in_array(effective_status($ride), ['completed', 'cancelled', 'expired'], true)) {
    json_error('validation', 'This ride has ended. The chat is read-only.', 400);
}

$mid = insert_row('chat_messages', [
    'chat_id' => $id,
    'sender_id' => (int) $user['id'],
    'body' => $text,
]);
// Sending means you have seen the chat up to your own message.
if ((int) $chat['user_a_id'] === (int) $user['id']) {
    q('UPDATE chats SET read_a_msg = ? WHERE id = ?', [$mid, $id]);
} else {
    q('UPDATE chats SET read_b_msg = ? WHERE id = ?', [$mid, $id]);
}
publish_event(
    'chat:' . $id,
    'chat.message',
    [
        'chat_id' => $id,
        'message_id' => $mid,
        'sender_id' => (int) $user['id'],
    ],
    [(int) $chat['user_a_id'], (int) $chat['user_b_id']]
);
json_success(message_out([
    'id' => $mid,
    'sender_id' => (int) $user['id'],
    'body' => $text,
    'created_at' => date('Y-m-d H:i:s'),
]), 201);
