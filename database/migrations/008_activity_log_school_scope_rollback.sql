-- Migration 008 rollback: remove the activity-log school scope.

ALTER TABLE `activity_log`
    DROP KEY `idx_activity_school_logged`,
    DROP COLUMN `school_id`;
