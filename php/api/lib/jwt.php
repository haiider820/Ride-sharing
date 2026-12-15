<?php
/**
 * Hand-rolled HS256 JSON Web Tokens.
 *
 * A JWT is base64url(header) . base64url(payload) . base64url(HMAC-SHA256),
 * so no library (and no Composer) is needed. Only HS256 is accepted on
 * decode; the signature is always verified before the payload is trusted.
 */
declare(strict_types=1);

function b64url_encode(string $data): string
{
    return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
}

function b64url_decode(string $data): string
{
    $decoded = base64_decode(strtr($data, '-_', '+/'), true);
    return $decoded === false ? '' : $decoded;
}

function jwt_encode(array $payload, string $secret): string
{
    $header = b64url_encode(json_encode(['alg' => 'HS256', 'typ' => 'JWT']));
    $body   = b64url_encode(json_encode($payload));
    $sig    = b64url_encode(hash_hmac('sha256', "$header.$body", $secret, true));
    return "$header.$body.$sig";
}

/** Verified payload, or null for a malformed, tampered or expired token. */
function jwt_decode(string $token, string $secret): ?array
{
    $parts = explode('.', $token);
    if (count($parts) !== 3) {
        return null;
    }
    [$header, $body, $sig] = $parts;

    $head = json_decode(b64url_decode($header), true);
    if (!is_array($head) || ($head['alg'] ?? '') !== 'HS256') {
        return null;
    }

    $expected = b64url_encode(hash_hmac('sha256', "$header.$body", $secret, true));
    if (!hash_equals($expected, $sig)) {
        return null;
    }

    $payload = json_decode(b64url_decode($body), true);
    if (!is_array($payload)) {
        return null;
    }
    if (isset($payload['exp']) && (int) $payload['exp'] < time()) {
        return null;
    }
    return $payload;
}
