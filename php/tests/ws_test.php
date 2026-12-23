<?php
/**
 * Unit tests for the WebSocket framing helpers (php/ws/lib.php).
 *
 * No socket and no database: frames are built by hand and pushed through
 * ws_consume exactly as the server would receive them.
 *
 *   php php/tests/ws_test.php
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/ws/lib.php';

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

/** A masked client frame, as a browser/app sends it. */
function client_frame(
    string $payload,
    int $opcode = 0x1,
    bool $fin = true,
    bool $masked = true
): string {
    $b0 = ($fin ? 0x80 : 0) | $opcode;
    $len = strlen($payload);
    $header = chr($b0);
    $maskBit = $masked ? 0x80 : 0;
    if ($len <= 125) {
        $header .= chr($maskBit | $len);
    } elseif ($len <= 65535) {
        $header .= chr($maskBit | 126) . pack('n', $len);
    } else {
        $header .= chr($maskBit | 127) . pack('J', $len);
    }
    if (!$masked) {
        return $header . $payload;
    }
    $mask = random_bytes(4);
    $out = '';
    for ($i = 0; $i < $len; $i++) {
        $out .= $payload[$i] ^ $mask[$i & 3];
    }
    return $header . $mask . $out;
}

/** @return array<string,mixed> */
function new_client(string $data = ''): array
{
    return [
        'in' => $data,
        'out' => '',
        'fragments' => '',
        'frag_opcode' => null,
        'closing' => null,
    ];
}

/**
 * @param array<string,mixed> $client
 * @return list<string>
 */
function drain(array &$client): array
{
    $messages = [];
    $collect = static function (array &$c, string $message) use (&$messages): void {
        $messages[] = $message;
    };
    ws_consume($client, $collect);
    return $messages;
}

// --- Server frames --------------------------------------------------------

$frame = ws_encode('hi');
check('encode short frame', $frame === "\x81\x02hi", bin2hex($frame));

$payload = str_repeat('a', 200);
$frame = ws_encode($payload);
check(
    'encode 16-bit length',
    substr($frame, 0, 4) === "\x81\x7e\x00\xc8" && substr($frame, 4) === $payload
);

$payload = str_repeat('b', 70000);
$frame = ws_encode($payload);
check(
    'encode 64-bit length',
    substr($frame, 0, 2) === "\x81\x7f"
        && unpack('J', substr($frame, 2, 8))[1] === 70000
        && substr($frame, 10) === $payload
);

$frame = ws_encode('p', 0x9);
check('encode ping opcode', $frame === "\x89\x01p", bin2hex($frame));

check('server frames are never masked', (ord(ws_encode('x')[1]) & 0x80) === 0);

// --- Client frames --------------------------------------------------------

$client = new_client(client_frame('hello'));
check('decode a masked text frame', drain($client) === ['hello']);

$client = new_client(client_frame('hello', masked: false));
drain($client);
check('unmasked client frame is a protocol error', $client['closing'] === 1002);

$client = new_client(client_frame('hel', fin: false) . client_frame('lo', opcode: 0x0));
check('reassemble a fragmented message', drain($client) === ['hello']);

$client = new_client(client_frame('one') . client_frame('two'));
check('two frames in one read', drain($client) === ['one', 'two']);

$partial = client_frame('complete');
$client = new_client(substr($partial, 0, 5));
$messages = drain($client);
check(
    'partial frame stays buffered',
    $messages === [] && $client['in'] === substr($partial, 0, 5) && $client['closing'] === null
);

$client = new_client(client_frame('ping-me', opcode: 0x9));
$messages = drain($client);
check(
    'ping is answered with pong',
    $messages === [] && $client['out'] === ws_encode('ping-me', 0xA)
);

$client = new_client(client_frame("\x03\xe8", opcode: 0x8));
drain($client);
check('close frame sets closing 1000', $client['closing'] === 1000);

$client = new_client(client_frame('ignored', opcode: 0x2));
check('binary messages are ignored', drain($client) === []);

$client = new_client(chr(0x81) . chr(0x80 | 127) . pack('J', WS_MAX_FRAME + 1));
drain($client);
check('oversized frame is rejected', $client['closing'] === 1009);

$client = new_client(client_frame('abc', opcode: 0x0));
drain($client);
check('continuation without a start is an error', $client['closing'] === 1002);

// --- Handshake headers and topics ----------------------------------------

$headers = ws_headers("GET /ws?token=t HTTP/1.1\r\nHost: example\r\nUpgrade: WebSocket\r\n\r\n");
check(
    'handshake headers are lower-cased',
    ($headers['upgrade'] ?? '') === 'WebSocket' && ($headers['host'] ?? '') === 'example'
);

check('topic public is valid', ws_topic_ok('public'));
check('topic ride:12 is valid', ws_topic_ok('ride:12'));
check('topic with injection is invalid', !ws_topic_ok('ride:12 OR 1=1'));
check('topic truncation is invalid', !ws_topic_ok('ride:"'));

echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
