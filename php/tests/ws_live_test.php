<?php
/**
 * Live test for the WebSocket server (php/ws/server.php).
 *
 * Start the server first, then run:
 *   php php/ws/server.php &
 *   php php/tests/ws_live_test.php
 *
 * Uses the same config.php/MySQL as the API. Inserts real ws_events rows and
 * checks they are pushed to a subscribed client over an actual socket.
 */
declare(strict_types=1);

$root = dirname(__DIR__);
require_once $root . '/config.php';
require_once $root . '/api/db.php';
require_once $root . '/api/lib/jwt.php';

$host = getenv('WS_HOST') ?: '127.0.0.1';
$port = (int) (getenv('WS_PORT') ?: 8447);

$fail = 0;
$pass = 0;

function check(string $label, bool $cond, string $extra = ''): void
{
    global $fail, $pass;
    if ($cond) {
        $pass++;
        echo "PASS  $label\n";
    } else {
        $fail++;
        echo "FAIL  $label" . ($extra !== '' ? "  [$extra]" : '') . "\n";
    }
}

/** Masked client frame. */
function frame(string $payload, int $opcode = 0x1): string
{
    $len = strlen($payload);
    $header = chr(0x80 | $opcode);
    $maskBit = 0x80;
    if ($len <= 125) {
        $header .= chr($maskBit | $len);
    } elseif ($len <= 65535) {
        $header .= chr($maskBit | 126) . pack('n', $len);
    } else {
        $header .= chr($maskBit | 127) . pack('J', $len);
    }
    $mask = random_bytes(4);
    $out = '';
    for ($i = 0; $i < $len; $i++) {
        $out .= $payload[$i] ^ $mask[$i & 3];
    }
    return $header . $mask . $out;
}

function read_exact($socket, int $n): string
{
    $data = '';
    while (strlen($data) < $n) {
        $chunk = fread($socket, $n - strlen($data));
        if ($chunk === false || $chunk === '') {
            break;
        }
        $data .= $chunk;
    }
    return $data;
}

/** One server frame as [opcode, payload], or null on timeout/close. */
function read_frame($socket): ?array
{
    $head = read_exact($socket, 2);
    if (strlen($head) < 2) {
        return null;
    }
    $opcode = ord($head[0]) & 0x0F;
    $len = ord($head[1]) & 0x7F;
    if ($len === 126) {
        $len = unpack('n', read_exact($socket, 2))[1];
    } elseif ($len === 127) {
        $len = unpack('J', read_exact($socket, 8))[1];
    }
    $payload = $len > 0 ? read_exact($socket, $len) : '';
    return [$opcode, $payload];
}

/** Next text frame as decoded JSON (skipping pings). */
function read_json($socket): ?array
{
    for ($i = 0; $i < 10; $i++) {
        $frame = read_frame($socket);
        if ($frame === null) {
            return null;
        }
        [$opcode, $payload] = $frame;
        if ($opcode === 0x9) {
            fwrite($socket, frame($payload, 0xA));
            continue;
        }
        if ($opcode !== 0x1) {
            continue;
        }
        $decoded = json_decode($payload, true);
        return is_array($decoded) ? $decoded : null;
    }
    return null;
}

$userIds = array_map('intval', array_column(
    fetch_all('SELECT id FROM users WHERE is_suspended = 0 ORDER BY id LIMIT 2'),
    'id'
));
if (count($userIds) < 2) {
    echo "SKIP  needs at least two users\n";
    exit(0);
}
[$meId, $otherId] = $userIds;
$token = jwt_encode(['user_id' => $meId, 'role' => 'user', 'exp' => time() + 300], JWT_SECRET);

$socket = @stream_socket_client("tcp://$host:$port", $errno, $errstr, 5);
if ($socket === false) {
    echo "SKIP  WebSocket server not running on $host:$port ($errstr)\n";
    exit(0);
}
stream_set_timeout($socket, 5);

$key = base64_encode(random_bytes(16));
fwrite(
    $socket,
    "GET /ws HTTP/1.1\r\n"
    . "Host: $host:$port\r\n"
    . "Authorization: Bearer $token\r\n"
    . "Upgrade: websocket\r\n"
    . "Connection: Upgrade\r\n"
    . "Sec-WebSocket-Key: $key\r\n"
    . "Sec-WebSocket-Version: 13\r\n\r\n"
);
$response = '';
while (!str_contains($response, "\r\n\r\n")) {
    $chunk = fread($socket, 1024);
    if ($chunk === false || $chunk === '') {
        break;
    }
    $response .= $chunk;
}
$expectedAccept = base64_encode(sha1($key . '258EAFA5-E914-47DA-95CA-C5AB0DC85B11', true));
check('handshake is 101 Switching Protocols', str_contains($response, '101 Switching Protocols'));
check('Sec-WebSocket-Accept matches', str_contains($response, $expectedAccept));

fwrite($socket, frame(json_encode(['subscribe' => 'public'])));
$ack = read_json($socket);
check('public subscription acknowledged', ($ack['type'] ?? '') === 'subscribed' && ($ack['topic'] ?? '') === 'public', json_encode($ack));

fwrite($socket, frame(json_encode(['subscribe' => "user:$meId"])));
$ack = read_json($socket);
check('personal subscription acknowledged', ($ack['type'] ?? '') === 'subscribed', json_encode($ack));

fwrite($socket, frame(json_encode(['subscribe' => "user:$otherId"])));
$ack = read_json($socket);
check(
    'subscribing to someone else\'s topic is refused',
    ($ack['type'] ?? '') === 'error' && ($ack['error'] ?? '') === 'forbidden',
    json_encode($ack)
);

$marker = 'ws-test-' . bin2hex(random_bytes(4));
insert_row('ws_events', [
    'topic' => 'public',
    'payload' => json_encode(['type' => 'feed.changed', 'data' => ['marker' => $marker]]),
]);
insert_row('ws_events', [
    'topic' => "user:$meId",
    'payload' => json_encode(['type' => 'ride.updated', 'data' => ['marker' => $marker], 'users' => [$meId]]),
]);

$first = read_json($socket);
check(
    'public event is pushed',
    ($first['type'] ?? '') === 'feed.changed' && ($first['data']['marker'] ?? '') === $marker,
    json_encode($first)
);
$second = read_json($socket);
check(
    'personal event is pushed to its user',
    ($second['type'] ?? '') === 'ride.updated' && ($second['topic'] ?? '') === "user:$meId",
    json_encode($second)
);

fwrite($socket, frame(json_encode(['type' => 'ping'])));
$pong = read_json($socket);
check('ping is answered with pong', ($pong['type'] ?? '') === 'pong', json_encode($pong));

fclose($socket);
q("DELETE FROM ws_events WHERE payload LIKE ?", ['%' . $marker . '%']);

echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
