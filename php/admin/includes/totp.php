<?php
/**
 * TOTP two-factor codes (RFC 6238, SHA-1, 30s step, 6 digits) - the
 * same codes Google Authenticator / Authy / 1Password generate.
 * Implemented directly: no external library needed for ~40 lines.
 */
declare(strict_types=1);

/** New base32 secret (160 bits), as authenticator apps expect. */
function totp_generate_secret(): string
{
    return totp_base32_encode(random_bytes(20));
}

function totp_base32_encode(string $bytes): string
{
    $alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    $out = '';
    $bits = 0;
    $value = 0;
    foreach (str_split($bytes) as $char) {
        $value = ($value << 8) | ord($char);
        $bits += 8;
        while ($bits >= 5) {
            $out .= $alphabet[($value >> ($bits - 5)) & 31];
            $bits -= 5;
        }
    }
    if ($bits > 0) {
        $out .= $alphabet[($value << (5 - $bits)) & 31];
    }
    return $out;
}

function totp_base32_decode(string $secret): string
{
    $alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    $secret = strtoupper(preg_replace('/[^A-Za-z2-7]/', '', $secret) ?? '');
    $out = '';
    $bits = 0;
    $value = 0;
    foreach (str_split($secret) as $char) {
        $value = ($value << 5) | strpos($alphabet, $char);
        $bits += 5;
        if ($bits >= 8) {
            $out .= chr(($value >> ($bits - 8)) & 255);
            $bits -= 8;
        }
    }
    return $out;
}

/** The 6-digit code for one 30-second counter value. */
function totp_code_at(string $secret, int $counter): string
{
    $hash = hash_hmac(
        'sha1',
        pack('N2', ($counter >> 32) & 0xFFFFFFFF, $counter & 0xFFFFFFFF),
        totp_base32_decode($secret),
        true
    );
    $offset = ord($hash[19]) & 0x0F;
    $binary = ((ord($hash[$offset]) & 0x7F) << 24)
        | ((ord($hash[$offset + 1]) & 0xFF) << 16)
        | ((ord($hash[$offset + 2]) & 0xFF) << 8)
        | (ord($hash[$offset + 3]) & 0xFF);
    return str_pad((string) ($binary % 1000000), 6, '0', STR_PAD_LEFT);
}

/** Verify a presented code, tolerating one step of clock drift. */
function totp_verify(string $secret, string $code): bool
{
    $code = preg_replace('/\D/', '', $code) ?? '';
    if (strlen($code) !== 6 || $secret === '') {
        return false;
    }
    $counter = intdiv(time(), 30);
    foreach ([$counter - 1, $counter, $counter + 1] as $candidate) {
        if (hash_equals(totp_code_at($secret, $candidate), $code)) {
            return true;
        }
    }
    return false;
}

/** otpauth:// URI for authenticator-app enrolment (paste or QR-encode). */
function totp_otpauth_uri(string $secret, string $account, string $issuer = 'Safar Admin'): string
{
    return 'otpauth://totp/' . rawurlencode($issuer . ':' . $account)
        . '?secret=' . $secret
        . '&issuer=' . rawurlencode($issuer)
        . '&algorithm=SHA1&digits=6&period=30';
}
