-- Migration 008: School-scoped activity log.
-- Records the school context of each activity so platform administrators'
-- actions inside a school appear in that school's activity feed.

ALTER TABLE `activity_log`
    ADD COLUMN `school_id` INT NOT NULL DEFAULT 1 AFTER `user_id`;

UPDATE `activity_log` al
JOIN `users` u ON u.id = al.user_id
SET al.school_id = u.school_id;

ALTER TABLE `activity_log`
    ADD KEY `idx_activity_school_logged` (`school_id`, `logged_at`);
