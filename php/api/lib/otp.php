<?php
/**
 * Phone OTP provider seam (F-05 identity gap).
 *
 * There is no SMS/WhatsApp provider wired up yet, and OTP is NOT enforced
 * anywhere: no endpoint calls this. It exists so the future provider
 * (e.g. WhatsApp Business API or a local SMS gateway) has one obvious
 * place to land, with the call sites designed around a bool result.
 *
 * TODO(identity): implement a real provider, store hashed codes with a
 * short expiry + attempt cap (auth_tokens can host purpose='phone_otp'
 * after an enum change), add request/verify endpoints, then gate
 * posting/requesting/bidding on a verified phone. Until then
 * NullOtpProvider honestly reports that nothing was sent.
 */
declare(strict_types=1);

interface OtpProvider
{
    /** Send $code to $phone (E.164-ish). True only if actually dispatched. */
    public function send(string $phone, string $code): bool;
}

final class NullOtpProvider implements OtpProvider
{
    public function send(string $phone, string $code): bool
    {
        error_log('OTP not sent: no provider configured (see api/lib/otp.php)');
        return false;
    }
}

function otp_provider(): OtpProvider
{
    // TODO(identity): return the configured provider once one exists,
    // e.g. based on an OTP_PROVIDER config constant.
    return new NullOtpProvider();
}

/** A 6-digit numeric code, for the future request endpoint. */
function otp_generate_code(): string
{
    return str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
}
