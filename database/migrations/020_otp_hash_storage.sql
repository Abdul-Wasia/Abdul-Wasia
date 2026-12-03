-- Reference DDL for browser/mobile SHA-256 OTP recovery; never run at worker startup.
-- Supported procedure: python -m database.migrate plan/apply with explicit target,
-- reviewed plan SHA, backup confirmation and table-copy/lock acknowledgement.
-- The runner checks the live definition, refuses unsafe custom attributes and
-- stale/concurrent plans, and never shrinks an already-wide column.
-- utf8mb4 VARCHAR(6)->VARCHAR(64) may require COPY/locking; no zero-downtime promise.
ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(64) NOT NULL;
