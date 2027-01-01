<?php
/**
 * Total unread chat messages for the signed-in user (for the tab badge).
 *
 * One aggregate query over the same chat window chats/list.php shows
 * (live rides + HISTORY_DAYS of history), so the badge never counts
 * chats the app no longer lists, and old chats stop costing a scan.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$me = (int) $user['id'];
$total = (int) fetch_val(
    'SELECT COUNT(m.id)
     FROM chats c
     JOIN ride_requests r ON r.id = c.ride_request_id
     JOIN ride_statuses s ON s.id = r.ride_status_id
     JOIN chat_messages m
       ON m.chat_id = c.id AND m.sender_id <> ?
      AND m.id > COALESCE(
            CASE WHEN c.user_a_id = ? THEN c.read_a_msg ELSE c.read_b_msg END,
            0
          )
     WHERE (c.user_a_id = ? OR c.user_b_id = ?)
       AND (s.status IN (\'active\',\'matched\',\'full\')
            OR s.departure_time >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))',
    [$me, $me, $me, $me]
);
json_success(['unread' => $total]);
