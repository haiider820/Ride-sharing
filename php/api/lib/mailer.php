<?php
/**
 * Outbound email, deliberately tiny.
 *
 * Uses PHP mail() when the deployment configures it. Config keys (all
 * optional, in config.php - see config.example.php; parent adds them):
 *
 *   MAIL_FROM      sender address, e.g. 'no-reply@safar.example'
 *   MAIL_FROM_NAME display name, e.g. 'Safar'
 *   APP_BASE_URL   public base URL, e.g. 'https://safar.example'
 *                  (used to build reset/verify/SOS links)
 *
 * With no MAIL_FROM configured the mailer is a clean no-op: it logs and
 * returns false, so signup / password reset / SOS never break just
 * because mail is not set up yet. Callers must not treat false as fatal.
 */
declare(strict_types=1);

function mailer_configured(): bool
{
    return defined('MAIL_FROM')
        && is_string(MAIL_FROM)
        && filter_var(MAIL_FROM, FILTER_VALIDATE_EMAIL) !== false;
}

/** Public base URL without trailing slash, or '' when not configured. */
function app_base_url(): string
{
    if (defined('APP_BASE_URL') && is_string(APP_BASE_URL) && APP_BASE_URL !== '') {
        return rtrim(APP_BASE_URL, '/');
    }
    return '';
}

/**
 * Send one plain-text email. Returns true only when mail() accepted it.
 * Never throws: notification failure must not fail the user's action.
 */
function send_mail(string $to, string $subject, string $body): bool
{
    $to = trim($to);
    if (filter_var($to, FILTER_VALIDATE_EMAIL) === false) {
        return false;
    }
    if (!mailer_configured()) {
        error_log('send_mail skipped (MAIL_FROM not configured): ' . $subject);
        return false;
    }
    // Strip anything that could smuggle extra headers.
    $subject = trim(str_replace(["\r", "\n"], ' ', $subject));
    $fromName = defined('MAIL_FROM_NAME') && is_string(MAIL_FROM_NAME)
        ? trim(str_replace(["\r", "\n", '<', '>'], ' ', MAIL_FROM_NAME))
        : '';
    $from = $fromName !== '' ? $fromName . ' <' . MAIL_FROM . '>' : MAIL_FROM;
    $headers = [
        'From: ' . $from,
        'Content-Type: text/plain; charset=utf-8',
        'X-Mailer: Safar',
    ];
    try {
        return mail($to, $subject, $body, implode("\r\n", $headers));
    } catch (Throwable $e) {
        error_log('send_mail failed: ' . $e->getMessage());
        return false;
    }
}
