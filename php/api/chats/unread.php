<?php
/** Total unread chat messages for the signed-in user (for the tab badge). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$me = (int) $user['id'];
$total = (int) fetch_val(
    'SELECT COALESCE(SUM(
        (SELECT COUNT(*) FROM chat_messages m
          WHERE m.chat_id = c.id AND m.sender_id <> ?
            AND m.id > COALESCE(
              CASE WHEN c.user_a_id = ? THEN c.read_a_msg ELSE c.read_b_msg END,
              0
            ))
     ), 0)
     FROM chats c WHERE c.user_a_id = ? OR c.user_b_id = ?',
    [$me, $me, $me, $me]
);
json_success(['unread' => $total]);
