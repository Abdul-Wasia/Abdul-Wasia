-- Rollback Migration 005: Multi-School Tenancy Support
-- Reverts tables to single-tenant state.

-- 1. Revert admission_applications
ALTER TABLE `admission_applications` DROP FOREIGN KEY `fk_admissions_school`;
ALTER TABLE `admission_applications` DROP INDEX `unique_school_app_ref`;
ALTER TABLE `admission_applications` ADD UNIQUE KEY `application_ref` (`application_ref`);
ALTER TABLE `admission_applications` DROP COLUMN `school_id`;

-- 2. Revert labs
ALTER TABLE `labs` DROP FOREIGN KEY `fk_labs_school`;
ALTER TABLE `labs` DROP INDEX `idx_labs_school`;
ALTER TABLE `labs` DROP COLUMN `school_id`;

-- 3. Revert offices
ALTER TABLE `offices` DROP FOREIGN KEY `fk_offices_school`;
ALTER TABLE `offices` DROP INDEX `idx_offices_school`;
ALTER TABLE `offices` DROP COLUMN `school_id`;

-- 4. Revert library_books
ALTER TABLE `library_books` DROP FOREIGN KEY `fk_library_books_school`;
ALTER TABLE `library_books` DROP INDEX `idx_library_books_school`;
ALTER TABLE `library_books` DROP COLUMN `school_id`;

-- 5. Revert school_events
ALTER TABLE `school_events` DROP FOREIGN KEY `fk_school_events_school`;
ALTER TABLE `school_events` DROP INDEX `idx_school_events_school`;
ALTER TABLE `school_events` DROP COLUMN `school_id`;

-- 6. Revert announcements
ALTER TABLE `announcements` DROP FOREIGN KEY `fk_announcements_school`;
ALTER TABLE `announcements` DROP INDEX `idx_announcements_school`;
ALTER TABLE `announcements` DROP COLUMN `school_id`;

-- 7. Revert teachers
ALTER TABLE `teachers` DROP FOREIGN KEY `fk_teachers_school`;
ALTER TABLE `teachers` DROP INDEX `idx_teachers_school`;
ALTER TABLE `teachers` DROP COLUMN `school_id`;

-- 8. Revert students
ALTER TABLE `students` DROP FOREIGN KEY `fk_students_school`;
ALTER TABLE `students` DROP INDEX `unique_school_student_sys_id`;
ALTER TABLE `students` ADD UNIQUE KEY `student_system_id` (`student_system_id`);
ALTER TABLE `students` DROP COLUMN `school_id`;

-- 9. Revert grades
ALTER TABLE `grades` DROP FOREIGN KEY `fk_grades_school`;
ALTER TABLE `grades` DROP INDEX `unique_school_grade`;
ALTER TABLE `grades` ADD UNIQUE KEY `name` (`name`);
ALTER TABLE `grades` DROP COLUMN `school_id`;

-- 10. Revert users
ALTER TABLE `users` DROP FOREIGN KEY `fk_users_school`;
ALTER TABLE `users` DROP INDEX `unique_school_username`;
ALTER TABLE `users` ADD UNIQUE KEY `username` (`username`);
ALTER TABLE `users` DROP COLUMN `school_id`;

-- 11. Drop schools table
DROP TABLE IF EXISTS `schools`;
