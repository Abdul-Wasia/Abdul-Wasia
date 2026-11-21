-- Migration 009: Per-school access expiry.
ALTER TABLE `schools`
    ADD COLUMN `subscription_expires_on` DATE NULL AFTER `status`;
