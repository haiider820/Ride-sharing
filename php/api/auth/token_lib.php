<?php
/**
 * Shared helpers for the auth endpoints in this folder: single-use
 * password-reset / email-verify tokens (auth_tokens table, hashed at
 * rest) and the emails that carry them. Not an endpoint itself.
 */
declare(strict_types=1);

if (realpath((string) ($_SERVER['SCRIPT_FILENAME'] ?? '')) === __FILE__) {
    http_response_code(404);
    exit;
}

require_once dirname(__DIR__) . '/lib/bootstrap.php';
require_once dirname(__DIR__) . '/lib/mailer.php';

/**
 * Mint a token for $purpose, invalidating any still-unused ones for the
 * same user+purpose. Returns the raw token (only its hash is stored).
 * Throws if auth_tokens is missing (migration not applied) - callers
 * that must not break (signup) wrap this in try/catch.
 */
function auth_token_issue(int $userId, string $purpose, int $ttlSeconds): string
{
    q(
        'UPDATE auth_tokens SET used_at = NOW()
         WHERE user_id = ? AND purpose = ? AND used_at IS NULL',
        [$userId, $purpose]
    );
    $raw = bin2hex(random_bytes(32));
    insert_row('auth_tokens', [
        'user_id' => $userId,
        'purpose' => $purpose,
        'token_hash' => hash('sha256', $raw),
        'expires_at' => date('Y-m-d H:i:s', time() + $ttlSeconds),
    ]);
    return $raw;
}

/**
 * Look up a presented token without consuming it. Null when unknown,
 * already used, or expired - callers give one generic error either way.
 */
function auth_token_find(string $raw, string $purpose): ?array
{
    if ($raw === '' || strlen($raw) > 128) {
        return null;
    }
    return fetch_one(
        'SELECT * FROM auth_tokens
         WHERE token_hash = ? AND purpose = ? AND used_at IS NULL
           AND expires_at > NOW()',
        [hash('sha256', $raw), $purpose]
    );
}

function auth_token_consume(int $tokenId): void
{
    q('UPDATE auth_tokens SET used_at = NOW() WHERE id = ?', [$tokenId]);
}

/** Revoke every refresh token a user holds (all devices). */
function revoke_all_refresh_tokens(int $userId): int
{
    return q('DELETE FROM refresh_tokens WHERE user_id = ?', [$userId])->rowCount();
}

/** Email a password-reset link/code. False when mail is not configured. */
function send_password_reset_email(array $user, string $rawToken): bool
{
    $base = app_base_url();
    $link = $base !== ''
        ? $base . '/reset-password?token=' . urlencode($rawToken)
        : 'Reset token: ' . $rawToken;
    return send_mail(
        (string) $user['email'],
        'Reset your Safar password',
        "Hi {$user['name']},\n\n"
        . "Someone asked to reset the password for your Safar account.\n"
        . "Open this link within 1 hour to choose a new password:\n\n"
        . $link . "\n\n"
        . "If this was not you, ignore this email - your password stays unchanged.\n"
    );
}

/** Email an email-verification link/code (7-day token). */
function send_verification_email(array $user, string $rawToken): bool
{
    $base = app_base_url();
    $link = $base !== ''
        ? $base . '/verify-email?token=' . urlencode($rawToken)
        : 'Verification token: ' . $rawToken;
    return send_mail(
        (string) $user['email'],
        'Verify your Safar email',
        "Hi {$user['name']},\n\n"
        . "Welcome to Safar. Confirm this email address belongs to you:\n\n"
        . $link . "\n\n"
        . "The link works for 7 days. You can keep using the app either way.\n"
    );
}
