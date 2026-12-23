<?php
/**
 * RFC 6455 framing helpers for the CO-Ride WebSocket server.
 *
 * Kept separate from server.php so the frame parser can be tested without
 * opening a socket or a database connection (php/tests/ws_test.php).
 */
declare(strict_types=1);

const WS_MAX_FRAME = 1048576;      // 1 MiB per message
const WS_MAX_OUT = 4194304;        // 4 MiB pending per client
const WS_MAX_HANDSHAKE = 16384;

/** Server -> client frame. Server frames are never masked. */
function ws_encode(string $payload, int $opcode = 0x1): string
{
    $len = strlen($payload);
    $header = chr(0x80 | ($opcode & 0x0F));
    if ($len <= 125) {
        $header .= chr($len);
    } elseif ($len <= 65535) {
        $header .= chr(126) . pack('n', $len);
    } else {
        $header .= chr(127) . pack('J', $len);
    }
    return $header . $payload;
}

/** Queue a frame; flushed by the select loop. */
function ws_queue(array &$client, string $payload, int $opcode = 0x1): void
{
    if (strlen($client['out']) + strlen($payload) > WS_MAX_OUT) {
        $client['closing'] = 1009;
        return;
    }
    $client['out'] .= ws_encode($payload, $opcode);
}

function ws_queue_json(array &$client, array $payload): void
{
    ws_queue(
        $client,
        json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE),
        0x1
    );
}

/** Lower-case header map from a raw HTTP handshake. */
function ws_headers(string $request): array
{
    $headers = [];
    $lines = preg_split("/\r\n/", $request) ?: [];
    array_shift($lines); // request line
    foreach ($lines as $line) {
        $pos = strpos($line, ':');
        if ($pos === false) {
            continue;
        }
        $name = strtolower(trim(substr($line, 0, $pos)));
        $value = trim(substr($line, $pos + 1));
        if ($name !== '') {
            $headers[$name] = $value;
        }
    }
    return $headers;
}

function ws_topic_ok(string $topic): bool
{
    return preg_match('/^(public|(ride|chat|user):[0-9]+)$/', $topic) === 1;
}

/**
 * Consume complete frames from the client buffer.
 *
 * The buffer may hold a partial frame (kept) or several frames (looped).
 * Client frames must be masked; fragmented text messages are reassembled;
 * ping is answered with pong; a protocol error sets $client['closing'] to
 * the close code the main loop should send.
 *
 * @param array<string,mixed>         $client
 * @param callable(array<string,mixed>&, string):void $onMessage
 */
function ws_consume(array &$client, callable $onMessage): void
{
    while (true) {
        $buffer = $client['in'];
        if (strlen($buffer) < 2) {
            return;
        }
        $b0 = ord($buffer[0]);
        $b1 = ord($buffer[1]);
        $fin = ($b0 & 0x80) !== 0;
        $opcode = $b0 & 0x0F;
        $masked = ($b1 & 0x80) !== 0;
        $len = $b1 & 0x7F;
        $offset = 2;

        if ($len === 126) {
            if (strlen($buffer) < 4) {
                return;
            }
            $len = unpack('n', substr($buffer, 2, 2))[1];
            $offset = 4;
        } elseif ($len === 127) {
            if (strlen($buffer) < 10) {
                return;
            }
            $len = unpack('J', substr($buffer, 2, 8))[1];
            $offset = 10;
        }

        if ($len < 0 || $len > WS_MAX_FRAME) {
            $client['closing'] = 1009;
            return;
        }
        // RFC 6455: every client frame must be masked.
        if (!$masked) {
            $client['closing'] = 1002;
            return;
        }
        if (strlen($buffer) < $offset + 4 + $len) {
            return; // wait for the rest
        }

        $mask = substr($buffer, $offset, 4);
        $payload = substr($buffer, $offset + 4, $len);
        $client['in'] = substr($buffer, $offset + 4 + $len);

        if ($payload !== '') {
            $out = '';
            for ($i = 0; $i < $len; $i++) {
                $out .= $payload[$i] ^ $mask[$i & 3];
            }
            $payload = $out;
        }

        switch ($opcode) {
            case 0x0: // continuation
                if ($client['frag_opcode'] === null) {
                    $client['closing'] = 1002;
                    return;
                }
                $client['fragments'] .= $payload;
                if (strlen($client['fragments']) > WS_MAX_FRAME) {
                    $client['closing'] = 1009;
                    return;
                }
                if ($fin) {
                    $message = $client['fragments'];
                    $op = $client['frag_opcode'];
                    $client['fragments'] = '';
                    $client['frag_opcode'] = null;
                    if ($op === 0x1) {
                        $onMessage($client, $message);
                    }
                }
                break;

            case 0x1: // text
            case 0x2: // binary: accepted only to be ignored
                if ($client['frag_opcode'] !== null) {
                    $client['closing'] = 1002;
                    return;
                }
                if ($fin) {
                    if ($opcode === 0x1) {
                        $onMessage($client, $payload);
                    }
                } else {
                    $client['frag_opcode'] = $opcode;
                    $client['fragments'] = $payload;
                }
                break;

            case 0x8: // close
                $client['closing'] = 1000;
                return;

            case 0x9: // ping -> pong
                ws_queue($client, $payload, 0xA);
                break;

            case 0xA: // pong
                break;

            default:
                $client['closing'] = 1002;
                return;
        }
    }
}
