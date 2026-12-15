<?php
/** Mark a chat as read (clears its unread badge). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$id = body_id($body, 'chat_id');
$chat = fetch_one('SELECT * FROM chats WHERE id = ?', [$id]);
if ($chat === null) {
    json_error('not_found', 'Chat not found.', 404);
}
$lastMessage = (int) fetch_val(
    'SELECT COALESCE(MAX(id), 0) FROM chat_messages WHERE chat_id = ?',
    [$id]
);
if ((int) $chat['user_a_id'] === (int) $user['id']) {
    q('UPDATE chats SET read_a_msg = ? WHERE id = ?', [$lastMessage, $id]);
} elseif ((int) $chat['user_b_id'] === (int) $user['id']) {
    q('UPDATE chats SET read_b_msg = ? WHERE id = ?', [$lastMessage, $id]);
} else {
    json_error('forbidden', 'Not your chat.', 403);
}
json_success(['chat_id' => (string) $id, 'unread_count' => 0]);
