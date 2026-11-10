-- Migration 007: Platform Super Admin Support
-- Adds is_super_admin flag to users table to support platform-level multi-school administration.
-- Safe, non-breaking, additive migration.

ALTER TABLE `users` ADD COLUMN IF NOT EXISTS `is_super_admin` TINYINT(1) NOT NULL DEFAULT 0 AFTER `is_active`;
