-- Migration 007 rollback: remove platform super-admin flag.
-- Only run when there are no platform administrator accounts that must be retained.

ALTER TABLE `users` DROP COLUMN `is_super_admin`;
