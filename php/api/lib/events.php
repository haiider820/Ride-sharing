<?php
/**
 * Realtime event queue.
 *
 * An endpoint that changes ride/chat state appends one row to ws_events.
 * The standalone WebSocket process (php/ws/server.php) polls that table and
 * fans each row out to subscribed clients, so no HTTP call is made between
 * processes and no Redis/queue service is needed.
 *
 * Realtime is best effort: a missing migration, an unreachable database or
 * a stopped socket server must never fail the user's action.
 */
declare(strict_types=1);

require_once __DIR__ . '/../db.php';

/**
 * Queue one realtime event.
 *
 * @param string       $topic   "ride:<id>", "chat:<id>", "public" ...
 * @param string       $type    Event name, e.g. "request.accepted".
 * @param array<mixed> $data    JSON-serialisable event body.
 * @param list<int>    $userIds Personal topics that should also receive it
 *                              (the socket server maps these to "user:<id>").
 */
function publish_event(
    string $topic,
    string $type,
    array $data = [],
    array $userIds = []
): void {
    if (!preg_match('/^(public|(ride|chat|user):[0-9]+)$/', $topic)) {
        return;
    }
    try {
        insert_row('ws_events', [
            'topic' => $topic,
            'payload' => json_encode(
                [
                    'type' => $type,
                    'data' => $data,
                    'users' => array_values(array_unique(array_map('intval', $userIds))),
                ],
                JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE
            ),
        ]);
    } catch (Throwable $e) {
        // Never break the request because realtime is unavailable.
        error_log('publish_event failed: ' . $e->getMessage());
    }
}
