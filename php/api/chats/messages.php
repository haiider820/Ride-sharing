<?php
/** Messages in a chat, oldest first. Participants only. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$id = query_id('chat_id');
$chat = fetch_one('SELECT * FROM chats WHERE id = ?', [$id]);
if ($chat === null) {
    json_error('not_found', 'Chat not found.', 404);
}
if ((int) $chat['user_a_id'] !== (int) $user['id']
    && (int) $chat['user_b_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your chat.', 403);
}
$rows = fetch_all(
    'SELECT * FROM chat_messages WHERE chat_id = ? ORDER BY created_at ASC, id ASC LIMIT 200',
    [$id]
);
json_success(array_map('message_out', $rows));
