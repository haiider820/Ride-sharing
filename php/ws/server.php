<?php
/**
 * CO-Ride WebSocket fan-out server (RFC 6455, no Composer, no Redis).
 *
 * The HTTP API never talks to this process. A mutating endpoint inserts one
 * row into `ws_events` (see api/lib/events.php) and this loop polls that
 * table every 300 ms, then pushes each row to the clients subscribed to its
 * topic or named in its `users` list. Framing lives in ws/lib.php.
 *
 * Run it on loopback and put Apache (mod_proxy_wstunnel) in front of it so
 * `wss://host:8446/ws` is the only public address:
 *
 *   WS_HOST=127.0.0.1 WS_PORT=8447 php php/ws/server.php
 *
 * Client protocol (JSON text frames):
 *   -> {"subscribe": "ride:12"}
 *   -> {"unsubscribe": "ride:12"}
 *   -> {"type": "ping"}
 *   <- {"type": "pong", "ts": 1700000000}
 *   <- {"topic": "ride:12", "id": 42, "type": "request.accepted", "data": {...}}
 *
 * `public` is readable without a token; ride/chat/user topics require a
 * valid access token (passed as ?token=...) and membership in that ride or
 * chat.
 */
declare(strict_types=1);

require_once __DIR__ . '/lib.php';
require_once dirname(__DIR__) . '/config.php';
require_once dirname(__DIR__) . '/api/db.php';
require_once dirname(__DIR__) . '/api/lib/jwt.php';

const WS_IDLE_SECONDS = 120;       // no inbound frame at all -> drop
const WS_PING_SECONDS = 30;
const WS_PRUNE_SECONDS = 60;

function ws_log(string $message): void
{
    fwrite(STDERR, '[' . date('Y-m-d H:i:s') . '] ' . $message . "\n");
}

/** Best-effort close frame, then the socket is removed from the pool. */
function ws_close(array &$clients, int $id, int $code = 1000): void
{
    if (!isset($clients[$id])) {
        return;
    }
    $client = $clients[$id];
    if ($client['handshaken'] && !$client['closed']) {
        @fwrite($client['socket'], ws_encode(pack('n', $code), 0x8));
    }
    @fclose($client['socket']);
    unset($clients[$id]);
}

/** May this signed-in user read this topic? `public` is open to everyone. */
function ws_can_subscribe(?int $userId, string $topic): bool
{
    if ($topic === 'public') {
        return true;
    }
    if ($userId === null) {
        return false;
    }
    [$kind, $rawId] = explode(':', $topic, 2);
    $id = (int) $rawId;
    try {
        if ($kind === 'user') {
            return $id === $userId;
        }
        if ($kind === 'chat') {
            return fetch_val(
                'SELECT 1 FROM chats WHERE id = ? AND (user_a_id = ? OR user_b_id = ?)',
                [$id, $userId, $userId]
            ) !== null;
        }
        if ($kind === 'ride') {
            $poster = fetch_val(
                'SELECT 1 FROM ride_statuses WHERE id = ? AND user_id = ?',
                [$id, $userId]
            );
            if ($poster !== null) {
                return true;
            }
            return fetch_val(
                "SELECT 1 FROM ride_requests
                 WHERE ride_status_id = ? AND requester_id = ? AND status = 'accepted'",
                [$id, $userId]
            ) !== null;
        }
    } catch (Throwable $e) {
        ws_log('subscribe check failed: ' . $e->getMessage());
    }
    return false;
}

/** @param array<string,mixed> $client */
function ws_on_message(array &$client, string $payload): void
{
    $message = json_decode($payload, true);
    if (!is_array($message)) {
        ws_queue_json($client, ['type' => 'error', 'error' => 'bad_message']);
        return;
    }

    if (isset($message['subscribe']) && is_string($message['subscribe'])) {
        $topic = trim($message['subscribe']);
        if (!ws_topic_ok($topic)) {
            ws_queue_json($client, ['type' => 'error', 'error' => 'bad_topic']);
            return;
        }
        if (!ws_can_subscribe($client['user_id'], $topic)) {
            ws_queue_json($client, ['type' => 'error', 'error' => 'forbidden', 'topic' => $topic]);
            return;
        }
        $client['topics'][$topic] = true;
        ws_queue_json($client, ['type' => 'subscribed', 'topic' => $topic]);
        return;
    }

    if (isset($message['unsubscribe']) && is_string($message['unsubscribe'])) {
        unset($client['topics'][trim($message['unsubscribe'])]);
        return;
    }

    if (($message['type'] ?? '') === 'ping') {
        ws_queue_json($client, ['type' => 'pong', 'ts' => time()]);
    }
}

/**
 * Read new rows from ws_events and push them out.
 *
 * @param array<int,array<string,mixed>> $clients
 */
function ws_fanout(array &$clients, int &$lastEventId): void
{
    try {
        $rows = fetch_all(
            'SELECT id, topic, payload FROM ws_events WHERE id > ? ORDER BY id ASC LIMIT 200',
            [$lastEventId]
        );
    } catch (Throwable $e) {
        ws_log('event poll failed: ' . $e->getMessage());
        return;
    }

    foreach ($rows as $row) {
        $lastEventId = (int) $row['id'];
        $event = json_decode((string) $row['payload'], true);
        if (!is_array($event)) {
            continue;
        }
        $users = array_map('intval', is_array($event['users'] ?? null) ? $event['users'] : []);
        unset($event['users']);
        $event['topic'] = (string) $row['topic'];
        $event['id'] = (int) $row['id'];
        $payload = json_encode($event, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);

        foreach ($clients as $id => $client) {
            if (!$client['handshaken'] || $client['closed']) {
                continue;
            }
            $subscribed = isset($client['topics'][$row['topic']]);
            $personal = $client['user_id'] !== null
                && in_array($client['user_id'], $users, true);
            if ($subscribed || $personal) {
                ws_queue($clients[$id], $payload, 0x1);
            }
        }
    }
}

// --- Bootstrap ------------------------------------------------------------

$host = getenv('WS_HOST') ?: '127.0.0.1';
$port = (int) (getenv('WS_PORT') ?: 8447);

$server = @stream_socket_server("tcp://$host:$port", $errno, $errstr);
if ($server === false) {
    ws_log("failed to listen on $host:$port: $errstr ($errno)");
    exit(1);
}
stream_set_blocking($server, false);

try {
    // Start at the newest event: history is not replayed. Clients have the
    // HTTP poll as their fallback, so a reconnect only needs live updates.
    $lastEventId = (int) (fetch_val('SELECT COALESCE(MAX(id), 0) FROM ws_events') ?? 0);
} catch (Throwable $e) {
    ws_log('cannot read ws_events (run schema.sql): ' . $e->getMessage());
    $lastEventId = 0;
}

/** @var array<int,array<string,mixed>> $clients */
$clients = [];
$running = true;
$lastPing = time();
$lastPrune = time();

if (function_exists('pcntl_async_signals')) {
    pcntl_async_signals(true);
    $stop = static function (): void {
        global $running;
        $running = false;
    };
    pcntl_signal(SIGTERM, $stop);
    pcntl_signal(SIGINT, $stop);
}

ws_log("listening on ws://$host:$port (events from id $lastEventId)");

while ($running) {
    $read = [$server];
    $write = [];
    foreach ($clients as $client) {
        $read[] = $client['socket'];
        if ($client['out'] !== '') {
            $write[] = $client['socket'];
        }
    }
    $except = null;
    $ready = @stream_select($read, $write, $except, 0, 300000);
    if ($ready === false) {
        // Interrupted by a signal; loop again so shutdown is quick.
        usleep(10000);
        continue;
    }

    foreach ($read as $socket) {
        if ($socket === $server) {
            while (($incoming = @stream_socket_accept($server, 0)) !== false) {
                stream_set_blocking($incoming, false);
                $clients[(int) $incoming] = [
                    'socket' => $incoming,
                    'handshaken' => false,
                    'in' => '',
                    'out' => '',
                    'fragments' => '',
                    'frag_opcode' => null,
                    'topics' => [],
                    'user_id' => null,
                    'last_seen' => time(),
                    'closed' => false,
                    'closing' => null,
                ];
            }
            continue;
        }

        $id = (int) $socket;
        if (!isset($clients[$id])) {
            continue;
        }

        $data = @fread($socket, 65536);
        if ($data === false || $data === '') {
            if ($data === false || feof($socket)) {
                ws_close($clients, $id);
            }
            continue;
        }

        $clients[$id]['last_seen'] = time();
        $clients[$id]['in'] .= $data;

        if (!$clients[$id]['handshaken']) {
            $buffer = $clients[$id]['in'];
            $end = strpos($buffer, "\r\n\r\n");
            if ($end === false) {
                if (strlen($buffer) > WS_MAX_HANDSHAKE) {
                    @fwrite($socket, "HTTP/1.1 431 Request Header Fields Too Large\r\nConnection: close\r\n\r\n");
                    ws_close($clients, $id, 1009);
                }
                continue;
            }

            $request = substr($buffer, 0, $end + 4);
            $clients[$id]['in'] = substr($buffer, $end + 4);
            $headers = ws_headers($request);

            $requestLine = strtok($request, "\r\n") ?: '';
            if (preg_match('#^GET\s+(\S+)\s+HTTP/1\.1$#i', $requestLine, $match) !== 1
                || !isset($headers['sec-websocket-key'])
                || strtolower($headers['upgrade'] ?? '') !== 'websocket'
                || ($headers['sec-websocket-version'] ?? '') !== '13') {
                @fwrite($socket, "HTTP/1.1 400 Bad Request\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
                ws_close($clients, $id, 1002);
                continue;
            }

            $accept = base64_encode(
                sha1(trim($headers['sec-websocket-key']) . '258EAFA5-E914-47DA-95CA-C5AB0DC85B11', true)
            );
            $clients[$id]['out'] .= "HTTP/1.1 101 Switching Protocols\r\n"
                . "Upgrade: websocket\r\n"
                . "Connection: Upgrade\r\n"
                . "Sec-WebSocket-Accept: $accept\r\n\r\n";
            $clients[$id]['handshaken'] = true;

            // Optional identity: Authorization: Bearer <JWT> (the app).
            // ?token= is still accepted for curl-based testing; the header
            // is preferred because query strings end up in access logs.
            $token = '';
            if (preg_match('/^Bearer\s+(.+)$/i', trim($headers['authorization'] ?? ''), $authMatch) === 1) {
                $token = trim($authMatch[1]);
            }
            if ($token === '') {
                $target = $match[1];
                $query = [];
                $question = strpos($target, '?');
                if ($question !== false) {
                    parse_str(substr($target, $question + 1), $query);
                }
                $token = is_string($query['token'] ?? null) ? $query['token'] : '';
            }
            if ($token !== '') {
                $claims = jwt_decode($token, JWT_SECRET);
                $userId = isset($claims['user_id']) ? (int) $claims['user_id'] : 0;
                if ($userId > 0) {
                    try {
                        $user = fetch_one(
                            'SELECT id FROM users WHERE id = ? AND is_suspended = 0',
                            [$userId]
                        );
                        if ($user !== null) {
                            $clients[$id]['user_id'] = (int) $user['id'];
                        }
                    } catch (Throwable $e) {
                        ws_log('token user lookup failed: ' . $e->getMessage());
                    }
                }
            }
        }

        if (!isset($clients[$id])) {
            continue; // bad handshake already dropped the client
        }
        ws_consume($clients[$id], 'ws_on_message');

        if ($clients[$id]['closing'] !== null) {
            ws_close($clients, $id, (int) $clients[$id]['closing']);
            continue;
        }
        if (strlen($clients[$id]['in']) > WS_MAX_FRAME) {
            ws_close($clients, $id, 1009);
        }
    }

    foreach ($write as $socket) {
        $id = (int) $socket;
        if (!isset($clients[$id]) || $clients[$id]['out'] === '') {
            continue;
        }
        $written = @fwrite($socket, $clients[$id]['out']);
        if ($written === false) {
            ws_close($clients, $id, 1011);
            continue;
        }
        $clients[$id]['out'] = substr($clients[$id]['out'], $written);
    }

    ws_fanout($clients, $lastEventId);

    $now = time();
    if ($now - $lastPing >= WS_PING_SECONDS) {
        $lastPing = $now;
        foreach ($clients as $id => $client) {
            if (!$client['handshaken'] || $client['closed']) {
                continue;
            }
            if ($now - $client['last_seen'] > WS_IDLE_SECONDS) {
                ws_close($clients, $id, 1001);
                continue;
            }
            ws_queue($clients[$id], '', 0x9);
        }
    }

    if ($now - $lastPrune >= WS_PRUNE_SECONDS) {
        $lastPrune = $now;
        try {
            q('DELETE FROM ws_events WHERE created_at < (NOW() - INTERVAL 10 MINUTE)');
        } catch (Throwable $e) {
            ws_log('prune failed: ' . $e->getMessage());
        }
    }
}

foreach (array_keys($clients) as $id) {
    ws_close($clients, (int) $id, 1001);
}
@fclose($server);
ws_log('stopped');
