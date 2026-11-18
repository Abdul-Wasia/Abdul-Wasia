"""
Utility helpers for sending transactional emails from SchoolSync.
Powered by Resend (https://resend.com) — simple API, no SMTP hassle.

Setup (one-time):
  1. Sign up free at https://resend.com
  2. Go to API Keys → Create API Key → copy it
  3. Paste it into RESEND_API_KEY in your .env file
  4. Set MAIL_FROM_ADDRESS to the sender address.
     • During development you can use: onboarding@resend.dev
       (Resend's built-in test address — works without a custom domain)
     • For production, add & verify your own domain in the Resend dashboard
       then use something like: noreply@yourdomain.com
"""

import os
import logging

logger = logging.getLogger(__name__)


def _get_resend_config():
    """Return (api_key, from_address, test_to_override) reliably."""
    try:
        from config import Config
        api_key = getattr(Config, 'RESEND_API_KEY', '') or os.getenv('RESEND_API_KEY', '')
        from_address = getattr(Config, 'MAIL_FROM_ADDRESS', 'onboarding@resend.dev') or os.getenv('MAIL_FROM_ADDRESS', 'onboarding@resend.dev')
        test_to = getattr(Config, 'RESEND_TEST_TO', '') or os.getenv('RESEND_TEST_TO', '')
    except Exception:
        api_key = os.getenv('RESEND_API_KEY', '')
        from_address = os.getenv('MAIL_FROM_ADDRESS', 'onboarding@resend.dev')
        test_to = os.getenv('RESEND_TEST_TO', '')

    try:
        from flask import current_app
        if current_app:
            api_key = current_app.config.get('RESEND_API_KEY') or api_key
            from_address = current_app.config.get('MAIL_FROM_ADDRESS') or from_address
            test_to = current_app.config.get('RESEND_TEST_TO') or test_to
    except Exception:
        pass

    return api_key, from_address, test_to


def send_email(to_address: str, subject: str, html_body: str, text_body: str = '') -> bool:
    """
    Send an email via Resend API.
    Returns True on success, False on failure (error is logged).
    """
    api_key, from_address, test_to = _get_resend_config()

    if not api_key:
        logger.error(
            "Email not sent: RESEND_API_KEY is missing. "
            "Add it to .env — get one free at https://resend.com"
        )
        return False

    if not from_address:
        from_address = 'onboarding@resend.dev'

    # When using onboarding@resend.dev, Resend only allows delivery to
    # the account's own verified email. Use RESEND_TEST_TO to override.
    effective_to = test_to if test_to else to_address
    if test_to and test_to != to_address:
        logger.warning(
            "DEV MODE: Redirecting email from '%s' → '%s' (RESEND_TEST_TO override)",
            to_address, test_to
        )

    try:
        import resend
        resend.api_key = api_key

        params: resend.Emails.SendParams = {
            "from": f"SchoolSync <{from_address}>",
            "to": [effective_to],
            "subject": subject,
            "html": html_body,
        }
        if text_body:
            params["text"] = text_body

        email = resend.Emails.send(params)
        logger.info("Email sent via Resend to %s — id: %s", to_address, email.get("id"))
        return True

    except Exception as exc:
        print("=" * 60)
        print(f"RESEND EMAIL FAILED: {exc}")
        print(f"From: {from_address}  |  To: {effective_to}")
        print("=" * 60)
        logger.error("=" * 60)
        logger.error("RESEND EMAIL FAILED — Full error:")
        logger.error("%s", exc)
        logger.error("From: %s  |  To: %s", from_address, effective_to)
        logger.error("=" * 60)
        return False


# ---------------------------------------------------------------------------
# Pre-built email templates
# ---------------------------------------------------------------------------

def send_otp_email(to_address: str, otp_code: str, school_name: str = 'SchoolSync') -> bool:
    """Send the OTP verification email for password reset."""

    # ── DEV HELPER ──────────────────────────────────────────────────────────
    # Always print OTP to console so you can test without email working.
    import os
    print(f"\n{'='*50}")
    print(f"  OTP for {to_address}:  {otp_code}")
    print(f"{'='*50}\n")
    # ────────────────────────────────────────────────────────────────────────
    subject = f'{school_name} – Your Password Reset Code'
    html_body = f"""
    <html>
      <body style="font-family: Arial, sans-serif; background:#f4f6f9; padding:30px;">
        <div style="max-width:480px;margin:auto;background:#fff;border-radius:8px;
                    padding:32px;box-shadow:0 2px 8px rgba(0,0,0,.1);">
          <h2 style="color:#2c3e50;margin-top:0;">{school_name}</h2>
          <p style="color:#555;">You requested a password reset. Use the OTP below to verify your identity.</p>
          <div style="font-size:40px;font-weight:bold;letter-spacing:14px;
                      text-align:center;color:#2563eb;padding:24px 0;
                      background:#f0f4ff;border-radius:8px;margin:16px 0;">
            {otp_code}
          </div>
          <p style="color:#888;font-size:13px;">
            This code is valid for <strong>10 minutes</strong>.<br>
            If you did not request a password reset, please ignore this email.
          </p>
          <hr style="border:none;border-top:1px solid #eee;margin:24px 0;">
          <p style="color:#aaa;font-size:12px;text-align:center;">
            &copy; {school_name} &mdash; School Management System
          </p>
        </div>
      </body>
    </html>
    """
    text_body = (
        f"{school_name} – Password Reset OTP\n\n"
        f"Your OTP code is: {otp_code}\n\n"
        f"This code expires in 10 minutes.\n"
        f"If you did not request this, ignore this email."
    )
    return send_email(to_address, subject, html_body, text_body)
