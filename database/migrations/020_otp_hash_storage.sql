-- Additive widening required by both browser and mobile SHA-256 OTP recovery.
-- Run only against the intended application database during approved migration.
ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(64) NOT NULL;
