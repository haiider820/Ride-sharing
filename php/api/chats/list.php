<?php
/** Your chats with the unread message count for each. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('GET');

$user = require_auth();
$me = (int) $user['id'];
$rows = fetch_all(
    'SELECT c.*, r.ride_status_id,
        s.status AS ride_status, s.departure_time AS ride_departure_time,
        (SELECT COUNT(*) FROM chat_messages m
          WHERE m.chat_id = c.id AND m.sender_id <> ?
            AND m.id > COALESCE(
              CASE WHEN c.user_a_id = ? THEN c.read_a_msg ELSE c.read_b_msg END,
              0
            )) AS unread_count
     FROM chats c
     JOIN ride_requests r ON r.id = c.ride_request_id
     JOIN ride_statuses s ON s.id = r.ride_status_id
     WHERE (c.user_a_id = ? OR c.user_b_id = ?)
       AND (s.status IN (\'active\',\'matched\',\'full\')
            OR s.departure_time >= DATE_SUB(NOW(), INTERVAL ' . HISTORY_DAYS . ' DAY))
     ORDER BY c.created_at DESC LIMIT 100',
    [$me, $me, $me, $me]
);
json_success(array_map('chat_out', $rows));
