"""SMS provider — pluggable. 'log' prints the code (dev only).
Implement a real provider (e.g. Twilio, local SMS gateway) in this file
and set SMS_PROVIDER to its name. The OTP itself is never logged in
production mode."""
import logging
import os

logger = logging.getLogger("co_ride.sms")


def send_otp_sms(phone: str, code: str) -> None:
    provider = os.environ.get("SMS_PROVIDER", "log")
    if provider == "log":
        if os.environ.get("DEV_MODE", "false").lower() == "true":
            logger.info("DEV OTP for %s: %s", phone, code)
        else:
            logger.info("OTP SMS queued for %s via log provider.", phone)
        return
    raise NotImplementedError(
        f"SMS provider '{provider}' is not implemented. "
        "Add it in app/sms.py."
    )
