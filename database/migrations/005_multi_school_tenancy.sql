-- Migration 005: Multi-School Tenancy Support
-- Enables multiple schools to operate on SchoolSync with full tenant isolation.
-- Safe, additive migration. Maps all existing records to SchoolSync Demo (id=1, code='DEMO').

-- 1. Create schools table
CREATE TABLE IF NOT EXISTS `schools` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `name` VARCHAR(150) NOT NULL,
    `code` VARCHAR(50) NOT NULL,
    `status` ENUM('Active', 'Inactive') NOT NULL DEFAULT 'Active',
    `contact_email` VARCHAR(100) NULL,
    `contact_phone` VARCHAR(30) NULL,
    `address` TEXT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_school_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 2. Seed default school for existing demo records
INSERT INTO `schools` (`id`, `name`, `code`, `status`, `contact_email`)
VALUES (1, 'SchoolSync Demo', 'DEMO', 'Active', 'admin@schoolsync.com')
ON DUPLICATE KEY UPDATE `code` = 'DEMO';

-- 3. Update users table for multi-school scoping
ALTER TABLE `users` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `users` DROP INDEX `username`;
ALTER TABLE `users` ADD CONSTRAINT `fk_users_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `users` ADD CONSTRAINT `unique_school_username` UNIQUE (`school_id`, `username`);

-- 4. Update grades table for multi-school scoping
ALTER TABLE `grades` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `grades` DROP INDEX `name`;
ALTER TABLE `grades` ADD CONSTRAINT `fk_grades_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `grades` ADD CONSTRAINT `unique_school_grade` UNIQUE (`school_id`, `name`);

-- 5. Update students table
ALTER TABLE `students` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `students` DROP INDEX `student_system_id`;
ALTER TABLE `students` ADD CONSTRAINT `fk_students_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `students` ADD CONSTRAINT `unique_school_student_sys_id` UNIQUE (`school_id`, `student_system_id`);

-- 6. Update teachers table
ALTER TABLE `teachers` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `teachers` ADD CONSTRAINT `fk_teachers_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `teachers` ADD INDEX `idx_teachers_school` (`school_id`);

-- 7. Update announcements table
ALTER TABLE `announcements` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `announcements` ADD CONSTRAINT `fk_announcements_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `announcements` ADD INDEX `idx_announcements_school` (`school_id`);

-- 8. Update school_events table
ALTER TABLE `school_events` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `school_events` ADD CONSTRAINT `fk_school_events_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `school_events` ADD INDEX `idx_school_events_school` (`school_id`);

-- 9. Update library_books table
ALTER TABLE `library_books` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `library_books` ADD CONSTRAINT `fk_library_books_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `library_books` ADD INDEX `idx_library_books_school` (`school_id`);

-- 10. Update offices table
ALTER TABLE `offices` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `offices` ADD CONSTRAINT `fk_offices_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `offices` ADD INDEX `idx_offices_school` (`school_id`);

-- 11. Update labs table
ALTER TABLE `labs` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `labs` ADD CONSTRAINT `fk_labs_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `labs` ADD INDEX `idx_labs_school` (`school_id`);

-- 12. Update admission_applications table
ALTER TABLE `admission_applications` ADD COLUMN IF NOT EXISTS `school_id` INT NOT NULL DEFAULT 1 AFTER `id`;
ALTER TABLE `admission_applications` DROP INDEX `application_ref`;
ALTER TABLE `admission_applications` ADD CONSTRAINT `fk_admissions_school` FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE;
ALTER TABLE `admission_applications` ADD CONSTRAINT `unique_school_app_ref` UNIQUE (`school_id`, `application_ref`);
