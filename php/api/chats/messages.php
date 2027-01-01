<?php
/**
 * Messages in a chat, oldest first. Participants only.
 *
 * Cursor pagination (additive; the response stays a bare list, so the
 * current app keeps working unchanged):
 *   no cursor   -> the LATEST page, ascending (a long chat now shows its
 *                  newest messages instead of being stuck at the first 200)
 *   after_id=N  -> messages after N, ascending (poll for new ones)
 *   before_id=N -> the page before N, ascending (scroll back)
 *   limit=1..200 (default 200)
 * Page state rides in headers: X-Has-More (0/1), X-Next-After-Id and
 * X-Next-Before-Id (the ids to pass as after_id / before_id next).
 */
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

$limit = max(1, min(200, (int) ($_GET['limit'] ?? 200)));
$afterId = isset($_GET['after_id']) ? max(0, (int) $_GET['after_id']) : null;
$beforeId = isset($_GET['before_id']) ? max(0, (int) $_GET['before_id']) : null;

// Fetch one extra row to know whether another page exists.
if ($afterId !== null) {
    $rows = fetch_all(
        'SELECT * FROM chat_messages WHERE chat_id = ? AND id > ?
         ORDER BY id ASC LIMIT ' . ($limit + 1),
        [$id, $afterId]
    );
    $hasMore = count($rows) > $limit;
    $rows = array_slice($rows, 0, $limit);
} else {
    $rows = $beforeId !== null
        ? fetch_all(
            'SELECT * FROM chat_messages WHERE chat_id = ? AND id < ?
             ORDER BY id DESC LIMIT ' . ($limit + 1),
            [$id, $beforeId]
        )
        : fetch_all(
            'SELECT * FROM chat_messages WHERE chat_id = ?
             ORDER BY id DESC LIMIT ' . ($limit + 1),
            [$id]
        );
    $hasMore = count($rows) > $limit;
    $rows = array_reverse(array_slice($rows, 0, $limit));
}

header('X-Has-More: ' . ($hasMore ? '1' : '0'));
if ($rows !== []) {
    header('X-Next-After-Id: ' . (int) $rows[count($rows) - 1]['id']);
    header('X-Next-Before-Id: ' . (int) $rows[0]['id']);
}
json_success(array_map('message_out', $rows));
