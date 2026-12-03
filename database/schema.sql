-- SchoolSync Database Schema
-- MySQL 8.0+

DROP DATABASE IF EXISTS `SchoolSync`;
CREATE DATABASE `SchoolSync` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE `SchoolSync`;

-- 0. schools
CREATE TABLE IF NOT EXISTS `schools` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `name` VARCHAR(150) NOT NULL,
    `code` VARCHAR(50) NOT NULL,
    `status` ENUM('Active', 'Inactive') NOT NULL DEFAULT 'Active',
    `subscription_expires_on` DATE NULL,
    `contact_email` VARCHAR(100) NULL,
    `contact_phone` VARCHAR(30) NULL,
    `address` TEXT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_school_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- School-wide leave routing and category allowance defaults
CREATE TABLE IF NOT EXISTS `school_leave_policies` (
    `school_id` INT PRIMARY KEY,
    `student_fa_threshold_days` SMALLINT UNSIGNED NOT NULL DEFAULT 2,
    `permanent_teacher_annual_days` SMALLINT UNSIGNED NOT NULL DEFAULT 20,
    `contract_teacher_annual_days` SMALLINT UNSIGNED NOT NULL DEFAULT 10,
    `updated_by` INT NULL,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 1. users
CREATE TABLE `users` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `username` VARCHAR(50) NOT NULL,
    `password` VARCHAR(255) NOT NULL,
    `user_type` ENUM('IT_Admin','GR_Office','Principal','Finance','FA','Teacher','Student') NOT NULL,
    `email` VARCHAR(100),
    `phone` VARCHAR(20),
    `is_active` TINYINT(1) DEFAULT 1,
    `is_super_admin` TINYINT(1) NOT NULL DEFAULT 0,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `last_login` TIMESTAMP NULL,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    UNIQUE KEY `unique_school_username` (`school_id`, `username`)
) ENGINE=InnoDB;

-- 1a. user_roles
CREATE TABLE `user_roles` (
    `user_id` INT NOT NULL,
    `school_id` INT NOT NULL,
    `user_type` ENUM('IT_Admin','Principal','Finance','FA','Teacher','Student') NOT NULL,
    `assigned_by` INT NULL,
    `assigned_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`user_id`, `user_type`),
    KEY `idx_user_roles_school_user` (`school_id`, `user_id`),
    KEY `idx_user_roles_school_type` (`school_id`, `user_type`),
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`assigned_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 2. activity_log
CREATE TABLE `activity_log` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `user_id` INT NOT NULL,
    `school_id` INT NOT NULL DEFAULT 1,
    `action` VARCHAR(100) NOT NULL,
    `details` TEXT,
    `ip_address` VARCHAR(45),
    `logged_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    KEY `idx_activity_school_logged` (`school_id`, `logged_at`)
) ENGINE=InnoDB;

-- 3. grades
CREATE TABLE `grades` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `name` VARCHAR(50) NOT NULL,
    `created_by` INT,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_school_grade` (`school_id`, `name`)
) ENGINE=InnoDB;

-- 4. sections
CREATE TABLE `sections` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `grade_id` INT NOT NULL,
    `name` VARCHAR(10) NOT NULL,
    `capacity` INT DEFAULT 40,
    FOREIGN KEY (`grade_id`) REFERENCES `grades`(`id`) ON DELETE CASCADE,
    UNIQUE KEY `unique_grade_section` (`grade_id`, `name`)
) ENGINE=InnoDB;

-- 5. subjects
CREATE TABLE `subjects` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `subject_name` VARCHAR(100) NOT NULL,
    `grade_id` INT NOT NULL,
    `type` ENUM('Theory','Practical') NOT NULL DEFAULT 'Theory',
    `description` TEXT,
    FOREIGN KEY (`grade_id`) REFERENCES `grades`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 6. offices
CREATE TABLE `offices` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `office_type` VARCHAR(50),
    `office_number` VARCHAR(20),
    `floor` INT,
    `capacity` INT,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    INDEX `idx_offices_school` (`school_id`)
) ENGINE=InnoDB;

-- 7. it_admins
CREATE TABLE `it_admins` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `user_id` INT NOT NULL UNIQUE,
    `name` VARCHAR(100) NOT NULL,
    `phone` VARCHAR(20),
    `role` VARCHAR(50) DEFAULT 'System Administrator',
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 8. gr_office
CREATE TABLE `gr_office` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `user_id` INT NOT NULL UNIQUE,
    `name` VARCHAR(100) NOT NULL,
    `phone` VARCHAR(20),
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 9. principals
CREATE TABLE `principals` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `user_id` INT NOT NULL UNIQUE,
    `name` VARCHAR(100) NOT NULL,
    `phone` VARCHAR(20),
    `office_id` INT,
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`office_id`) REFERENCES `offices`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 10. fa
CREATE TABLE `fa` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `user_id` INT NOT NULL UNIQUE,
    `name` VARCHAR(100) NOT NULL,
    `phone` VARCHAR(20),
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 10a. finance_office
CREATE TABLE `finance_office` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `user_id` INT NOT NULL UNIQUE,
    `name` VARCHAR(100) NOT NULL,
    `phone` VARCHAR(20),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 11. teachers
CREATE TABLE `teachers` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `user_id` INT NOT NULL UNIQUE,
    `name` VARCHAR(100) NOT NULL,
    `subject` VARCHAR(100),
    `qualification` VARCHAR(100),
    `phone` VARCHAR(20),
    `email` VARCHAR(100),
    `hire_date` DATE,
    `office_id` INT,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`office_id`) REFERENCES `offices`(`id`) ON DELETE SET NULL,
    INDEX `idx_teachers_school` (`school_id`)
) ENGINE=InnoDB;

-- 12. students
CREATE TABLE `students` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `user_id` INT NOT NULL UNIQUE,
    `student_system_id` VARCHAR(20) NOT NULL,
    `gr_number` VARCHAR(40) NULL,
    `admission_number` VARCHAR(40) NULL,
    `name` VARCHAR(100) NOT NULL,
    `father_name` VARCHAR(100),
    `section_id` INT,
    `roll_number` VARCHAR(20),
    `academic_stream` VARCHAR(60) NULL,
    `dob` DATE,
    `gender` ENUM('Male','Female','Other'),
    `blood_group` VARCHAR(10),
    `address` TEXT,
    `parent_contact` VARCHAR(20),
    `emergency_contact_name` VARCHAR(100),
    `emergency_contact_phone` VARCHAR(20),
    `emergency_relation` VARCHAR(50),
    `medical_notes` TEXT,
    `admission_date` DATE,
    `status` ENUM('PendingLogin','Active','Inactive') DEFAULT 'PendingLogin',
    `verification_status` ENUM('Pending','Verified','Rejected') DEFAULT 'Pending',
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_school_student_sys_id` (`school_id`, `student_system_id`),
    UNIQUE KEY `unique_school_gr_number` (`school_id`, `gr_number`),
    UNIQUE KEY `unique_school_admission_number` (`school_id`, `admission_number`),
    INDEX `idx_students_school` (`school_id`),
    INDEX `idx_students_school_status_name` (`school_id`, `status`, `name`, `id`),
    INDEX `idx_students_school_status_roll` (`school_id`, `status`, `roll_number`, `id`),
    INDEX `idx_students_school_name` (`school_id`, `name`, `id`),
    INDEX `idx_students_school_roll` (`school_id`, `roll_number`, `id`)
) ENGINE=InnoDB;

-- 13. document_verification
CREATE TABLE `document_verification` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `student_id` INT NOT NULL,
    `document_type` ENUM('Birth Certificate','Previous School Record','ID Proof','Address Proof','Other') NOT NULL,
    `document_path` VARCHAR(255) NOT NULL,
    `verification_status` ENUM('Pending','Verified','Rejected') DEFAULT 'Pending',
    `verified_by_gr_id` INT,
    `verified_date` TIMESTAMP NULL,
    `remarks` TEXT,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`verified_by_gr_id`) REFERENCES `gr_office`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 14. labs
CREATE TABLE `labs` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `lab_name` VARCHAR(100) NOT NULL,
    `lab_type` ENUM('Computer','Science','Language','Other') NOT NULL,
    `floor` INT,
    `capacity` INT,
    `equipment_list` TEXT,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    INDEX `idx_labs_school` (`school_id`)
) ENGINE=InnoDB;

-- 15. subject_teachers
CREATE TABLE `subject_teachers` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `teacher_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `section_id` INT NOT NULL,
    `assigned_by` INT,
    `assigned_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`assigned_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_teacher_subject_section` (`teacher_id`, `subject_id`, `section_id`)
) ENGINE=InnoDB;

-- 16. class_requests
CREATE TABLE `class_requests` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `teacher_id` INT NOT NULL,
    `class_name` VARCHAR(100),
    `grade_id` INT NOT NULL,
    `section_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `reason` TEXT,
    `status` ENUM('Pending','Approved','Rejected') DEFAULT 'Pending',
    `fa_response_note` TEXT,
    `requested_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `reviewed_at` TIMESTAMP NULL,
    `reviewed_by_fa_id` INT,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`grade_id`) REFERENCES `grades`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`reviewed_by_fa_id`) REFERENCES `fa`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 17. timetable
CREATE TABLE `timetable` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `section_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `day` ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    `period` INT NOT NULL,
    `start_time` TIME NOT NULL,
    `end_time` TIME NOT NULL,
    `room_type` ENUM('Classroom','Lab') DEFAULT 'Classroom',
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    UNIQUE KEY `unique_section_day_period` (`section_id`, `day`, `period`)
) ENGINE=InnoDB;

-- 17a. school timetable setup and generation
CREATE TABLE `school_timetable_days` (
    `school_id` INT NOT NULL,
    `day` ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    PRIMARY KEY (`school_id`, `day`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `school_timetable_periods` (
    `school_id` INT NOT NULL,
    `period` TINYINT UNSIGNED NOT NULL,
    `label` VARCHAR(50) NOT NULL,
    `start_time` TIME NOT NULL,
    `end_time` TIME NOT NULL,
    PRIMARY KEY (`school_id`, `period`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `school_timetable_breaks` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `label` VARCHAR(50) NOT NULL,
    `after_period` TINYINT UNSIGNED NOT NULL,
    `start_time` TIME NOT NULL,
    `end_time` TIME NOT NULL,
    UNIQUE KEY `unique_school_break_after_period` (`school_id`, `after_period`),
    FOREIGN KEY (`school_id`, `after_period`)
        REFERENCES `school_timetable_periods`(`school_id`, `period`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `school_timetable_day_period_counts` (
    `school_id` INT NOT NULL,
    `day` ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    `period_count` TINYINT UNSIGNED NOT NULL,
    `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`school_id`, `day`),
    CONSTRAINT `chk_day_period_count` CHECK (`period_count` BETWEEN 1 AND 8),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `timetable_course_loads` (
    `assignment_id` INT PRIMARY KEY,
    `periods_per_week` TINYINT UNSIGNED NOT NULL,
    `updated_by` INT NULL,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (`assignment_id`) REFERENCES `subject_teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`updated_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `teacher_availability` (
    `school_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `day` ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    `period` TINYINT UNSIGNED NOT NULL,
    PRIMARY KEY (`teacher_id`, `day`, `period`),
    INDEX `idx_teacher_availability_school_day` (`school_id`, `day`, `period`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `teacher_availability_submissions` (
    `teacher_id` INT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `status` ENUM('Submitted','Reviewed') NOT NULL DEFAULT 'Submitted',
    `submitted_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `reviewed_at` TIMESTAMP NULL,
    `reviewed_by` INT NULL,
    INDEX `idx_availability_review_queue` (`school_id`, `status`, `submitted_at`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`reviewed_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `timetable_generation_drafts` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `created_by` INT NOT NULL,
    `status` ENUM('Draft','Published') NOT NULL DEFAULT 'Draft',
    `unplaced_count` INT UNSIGNED NOT NULL DEFAULT 0,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `published_at` TIMESTAMP NULL,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    INDEX `idx_timetable_drafts_school_status` (`school_id`, `status`, `created_at`)
) ENGINE=InnoDB;

CREATE TABLE `timetable_draft_slots` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `draft_id` INT NOT NULL,
    `assignment_id` INT NOT NULL,
    `occurrence` TINYINT UNSIGNED NOT NULL,
    `section_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `day` ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    `period` TINYINT UNSIGNED NOT NULL,
    `start_time` TIME NOT NULL,
    `end_time` TIME NOT NULL,
    `room_type` ENUM('Classroom','Lab') NOT NULL DEFAULT 'Classroom',
    UNIQUE KEY `unique_draft_section_day_period` (`draft_id`, `section_id`, `day`, `period`),
    UNIQUE KEY `unique_draft_teacher_day_period` (`draft_id`, `teacher_id`, `day`, `period`),
    UNIQUE KEY `unique_draft_assignment_occurrence` (`draft_id`, `assignment_id`, `occurrence`),
    FOREIGN KEY (`draft_id`) REFERENCES `timetable_generation_drafts`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`assignment_id`) REFERENCES `subject_teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `timetable_draft_unplaced` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `draft_id` INT NOT NULL,
    `assignment_id` INT NOT NULL,
    `occurrence` TINYINT UNSIGNED NOT NULL,
    `reason` VARCHAR(255) NOT NULL,
    FOREIGN KEY (`draft_id`) REFERENCES `timetable_generation_drafts`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`assignment_id`) REFERENCES `subject_teachers`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 18. attendance
CREATE TABLE `attendance` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `student_id` INT NOT NULL,
    `section_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `date` DATE NOT NULL,
    `status` ENUM('Present','Absent','Late','Leave') NOT NULL,
    `attendance_duration` ENUM('FullDay','HalfDay') NOT NULL DEFAULT 'FullDay',
    `attendance_notes` TEXT NULL,
    `marked_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `is_locked` TINYINT(1) DEFAULT 0,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    UNIQUE KEY `unique_attendance` (`student_id`, `section_id`, `subject_id`, `date`)
) ENGINE=InnoDB;

-- 19. teacher_attendance
CREATE TABLE `teacher_attendance` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `teacher_id` INT NOT NULL,
    `date` DATE NOT NULL,
    `status` ENUM('Present','Absent','Late','Leave') NOT NULL,
    `marked_by_fa_id` INT,
    `notes` TEXT,
    `marked_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `is_locked` TINYINT(1) DEFAULT 0,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`marked_by_fa_id`) REFERENCES `fa`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_teacher_attendance` (`teacher_id`, `date`)
) ENGINE=InnoDB;

-- 20. substitutions
CREATE TABLE `substitutions` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `date` DATE NOT NULL,
    `absent_teacher_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `section_id` INT NOT NULL,
    `substitute_teacher_id` INT NOT NULL,
    `assigned_by_fa_id` INT NOT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`absent_teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`substitute_teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`assigned_by_fa_id`) REFERENCES `fa`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 21. assignments
CREATE TABLE `assignments` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `title` VARCHAR(200) NOT NULL,
    `instructions` TEXT,
    `subject_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `due_date` DATETIME NOT NULL,
    `total_marks` INT DEFAULT 100,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 22. assignment_sections
CREATE TABLE `assignment_sections` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `assignment_id` INT NOT NULL,
    `section_id` INT NOT NULL,
    FOREIGN KEY (`assignment_id`) REFERENCES `assignments`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    UNIQUE KEY `unique_assignment_section` (`assignment_id`, `section_id`)
) ENGINE=InnoDB;

-- 23. submissions
CREATE TABLE `submissions` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `assignment_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `file_path` VARCHAR(255),
    `text_response` TEXT,
    `submitted_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `marks_obtained` DECIMAL(5,2),
    `feedback` TEXT,
    `graded_by` INT,
    `graded_at` TIMESTAMP NULL,
    FOREIGN KEY (`assignment_id`) REFERENCES `assignments`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`graded_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_submission` (`assignment_id`, `student_id`)
) ENGINE=InnoDB;

-- 24. homework
CREATE TABLE `homework` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `title` VARCHAR(200) NOT NULL,
    `instructions` TEXT,
    `subject_id` INT NOT NULL,
    `section_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `due_date` DATETIME NOT NULL,
    `total_marks` INT DEFAULT 100,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 25. homework_submissions
CREATE TABLE `homework_submissions` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `homework_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `text_response` TEXT,
    `file_path` VARCHAR(255),
    `submitted_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `marks_obtained` DECIMAL(5,2),
    `graded_by` INT,
    `graded_at` TIMESTAMP NULL,
    FOREIGN KEY (`homework_id`) REFERENCES `homework`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`graded_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_homework_submission` (`homework_id`, `student_id`)
) ENGINE=InnoDB;

-- 26. results
CREATE TABLE `results` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `student_id` INT NOT NULL,
    `subject_id` INT NOT NULL,
    `exam_type` ENUM(
        'Quiz','Assignment','Monthly Test','First Term','Mid-Term',
        'Final-Term','Final Term','Pre-Board / Send-Up','Send-Up'
    ) NOT NULL,
    `marks_obtained` DECIMAL(5,2) NOT NULL,
    `total_marks` DECIMAL(5,2) NOT NULL,
    `grade` VARCHAR(2),
    `exam_date` DATE NOT NULL,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 27. notifications
CREATE TABLE `notifications` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `user_id` INT NOT NULL,
    `message` TEXT NOT NULL,
    `type` VARCHAR(50),
    `is_read` TINYINT(1) DEFAULT 0,
    `link` VARCHAR(255),
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 28. announcements
CREATE TABLE `announcements` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `title` VARCHAR(200) NOT NULL,
    `content` TEXT NOT NULL,
    `posted_by` INT NOT NULL,
    `target_role` ENUM('All','Student','Teacher','FA','Finance','Principal','IT_Admin') NOT NULL DEFAULT 'All',
    `priority` ENUM('Normal','High','Urgent') NOT NULL DEFAULT 'Normal',
    `category` VARCHAR(50) NOT NULL DEFAULT 'General',
    `grade_id` INT,
    `section_id` INT,
    `is_active` TINYINT(1) DEFAULT 1,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`posted_by`) REFERENCES `users`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`grade_id`) REFERENCES `grades`(`id`) ON DELETE SET NULL,
    FOREIGN KEY (`section_id`) REFERENCES `sections`(`id`) ON DELETE SET NULL,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    INDEX `idx_announcements_school` (`school_id`)
) ENGINE=InnoDB;

-- 29. fee_structure
CREATE TABLE `fee_structure` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `grade_id` INT NOT NULL UNIQUE,
    `amount` DECIMAL(10,2) NOT NULL,
    `created_by` INT,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (`grade_id`) REFERENCES `grades`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 30. student_fees
CREATE TABLE `student_fees` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `student_id` INT NOT NULL,
    `month_year` VARCHAR(7) NOT NULL,
    `status` ENUM('Paid','Unpaid') DEFAULT 'Unpaid',
    `marked_by_fa_id` INT,
    `marked_by_user_id` INT,
    `marked_at` TIMESTAMP NULL,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`marked_by_fa_id`) REFERENCES `fa`(`id`) ON DELETE SET NULL,
    FOREIGN KEY (`marked_by_user_id`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_student_fee` (`student_id`, `month_year`)
) ENGINE=InnoDB;

-- 30a. teacher payroll profiles
CREATE TABLE `teacher_payroll_profiles` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `teacher_id` INT NOT NULL UNIQUE,
    `employment_type` ENUM('Permanent','Contract') NOT NULL DEFAULT 'Permanent',
    `monthly_salary` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    `annual_leave_days` SMALLINT UNSIGNED NOT NULL DEFAULT 20,
    `deduction_basis` ENUM('PerDay','PerHalfDay','PerClass') NOT NULL DEFAULT 'PerDay',
    `working_days_per_month` TINYINT UNSIGNED NOT NULL DEFAULT 22,
    `updated_by` INT NULL,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`updated_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 30b. teacher leave requests
CREATE TABLE `teacher_leave_requests` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `leave_date` DATE NOT NULL,
    `leave_type` ENUM('FullDay','HalfDay') NOT NULL DEFAULT 'FullDay',
    `reason` TEXT NOT NULL,
    `status` ENUM('Pending','Approved','Rejected') NOT NULL DEFAULT 'Pending',
    `reviewed_by` INT NULL,
    `reviewed_at` TIMESTAMP NULL,
    `review_note` TEXT,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`reviewed_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_teacher_leave_date` (`teacher_id`, `leave_date`),
    INDEX `idx_teacher_leave_school_date` (`school_id`, `leave_date`, `status`)
) ENGINE=InnoDB;

-- 30c. payroll run and immutable salary snapshots
CREATE TABLE `payroll_runs` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `month_year` CHAR(7) NOT NULL,
    `created_by` INT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    UNIQUE KEY `unique_school_payroll_month` (`school_id`, `month_year`)
) ENGINE=InnoDB;

CREATE TABLE `payroll_items` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `payroll_run_id` INT NOT NULL,
    `teacher_id` INT NOT NULL,
    `employment_type` ENUM('Permanent','Contract') NOT NULL,
    `monthly_salary` DECIMAL(12,2) NOT NULL,
    `annual_leave_days` SMALLINT UNSIGNED NOT NULL,
    `leave_used_days` DECIMAL(6,2) NOT NULL DEFAULT 0,
    `excess_leave_days` DECIMAL(6,2) NOT NULL DEFAULT 0,
    `classes_missed` DECIMAL(8,2) NOT NULL DEFAULT 0,
    `deduction_basis` ENUM('PerDay','PerHalfDay','PerClass') NOT NULL,
    `deduction_amount` DECIMAL(12,2) NOT NULL DEFAULT 0,
    `net_salary` DECIMAL(12,2) NOT NULL DEFAULT 0,
    `attendance_present_days` SMALLINT UNSIGNED NULL,
    `attendance_absent_days` SMALLINT UNSIGNED NULL,
    `attendance_late_days` SMALLINT UNSIGNED NULL,
    `attendance_leave_days` SMALLINT UNSIGNED NULL,
    `excess_attendance_days` DECIMAL(6,2) NULL,
    `excess_approved_leave_days` DECIMAL(6,2) NULL,
    `attendance_deduction_amount` DECIMAL(12,2) NULL,
    `approved_leave_deduction_amount` DECIMAL(12,2) NULL,
    FOREIGN KEY (`payroll_run_id`) REFERENCES `payroll_runs`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    UNIQUE KEY `unique_payroll_teacher` (`payroll_run_id`, `teacher_id`)
) ENGINE=InnoDB;

-- OTP table for password reset
CREATE TABLE `otp_codes` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `email` VARCHAR(100) NOT NULL,
    `code` VARCHAR(64) NOT NULL,
    `is_used` TINYINT(1) DEFAULT 0,
    `expires_at` TIMESTAMP NOT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    INDEX `idx_otp_school_email` (`school_id`, `email`, `is_used`, `created_at`)
) ENGINE=InnoDB;

-- 31. school_events
CREATE TABLE `school_events` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `title` VARCHAR(200) NOT NULL,
    `description` TEXT,
    `event_type` ENUM('Holiday','Exam','Sports','Meeting','Academic','Celebration') NOT NULL DEFAULT 'Academic',
    `start_date` DATE NOT NULL,
    `end_date` DATE NOT NULL,
    `target_audience` ENUM('All','Student','Teacher','Staff') NOT NULL DEFAULT 'All',
    `created_by` INT,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    INDEX `idx_school_events_school` (`school_id`)
) ENGINE=InnoDB;

-- 32. student_conduct_logs
CREATE TABLE `student_conduct_logs` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `student_id` INT NOT NULL,
    `recorded_by` INT NOT NULL,
    `log_type` ENUM('Commendation','Achievement','Discipline_Warning','Attendance_Notice') NOT NULL DEFAULT 'Commendation',
    `title` VARCHAR(200) NOT NULL,
    `description` TEXT NOT NULL,
    `incident_date` DATE NOT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`recorded_by`) REFERENCES `users`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 33. student_certificates
CREATE TABLE `student_certificates` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `certificate_number` VARCHAR(50) NOT NULL UNIQUE,
    `student_id` INT NOT NULL,
    `certificate_type` ENUM('Bonafide','Character','Transfer','Leaving','Suspension','Admission','Pass') NOT NULL DEFAULT 'Bonafide',
    `reason` VARCHAR(255),
    `effective_date` DATE NULL,
    `academic_session` VARCHAR(20) NULL,
    `result_details` VARCHAR(255) NULL,
    `issued_date` DATE NOT NULL,
    `issued_by` INT,
    `remarks` TEXT,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    KEY `idx_cert_student_type_issued` (`student_id`, `certificate_type`, `issued_date`, `id`),
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`issued_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `student_certificate_receipts` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `certificate_id` INT NOT NULL,
    `received_by_user_id` INT NULL,
    `received_by_name` VARCHAR(100) NOT NULL,
    `received_by_role` VARCHAR(40) NOT NULL,
    `received_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_student_certificate_receipt` (`certificate_id`),
    KEY `idx_certificate_receipts_school_student` (`school_id`, `student_id`, `received_at`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`certificate_id`) REFERENCES `student_certificates`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`received_by_user_id`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `student_previous_academic_records` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `previous_school` VARCHAR(150) NOT NULL,
    `previous_grade` VARCHAR(80) NULL,
    `academic_year` VARCHAR(20) NULL,
    `record_type` ENUM('Subject','Assignment','Result','Attendance','Note','Other') NOT NULL,
    `subject_name` VARCHAR(150) NULL,
    `title` VARCHAR(200) NOT NULL,
    `record_date` DATE NULL,
    `details` TEXT NULL,
    `marks_obtained` DECIMAL(8,2) NULL,
    `total_marks` DECIMAL(8,2) NULL,
    `file_path` VARCHAR(255) NULL,
    `created_by` INT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    KEY `idx_previous_records_student` (`school_id`, `student_id`, `academic_year`, `record_date`, `id`),
    KEY `idx_previous_records_subject` (`school_id`, `student_id`, `subject_name`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 33a. Board marksheet batch intake and student collection register
CREATE TABLE `board_marksheet_batches` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `board_name` VARCHAR(120) NOT NULL,
    `academic_session` VARCHAR(20) NOT NULL,
    `class_level` ENUM('9','10','11','12') NOT NULL,
    `batch_reference` VARCHAR(80) NULL,
    `received_date` DATE NOT NULL,
    `total_marksheets` INT UNSIGNED NOT NULL,
    `collected_count` INT UNSIGNED NOT NULL DEFAULT 0,
    `notes` VARCHAR(500) NULL,
    `received_by_user_id` INT NULL,
    `received_by_name` VARCHAR(100) NOT NULL,
    `received_by_role` VARCHAR(40) NOT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_school_marksheet_reference` (`school_id`, `batch_reference`),
    KEY `idx_marksheet_batches_school_class_session` (`school_id`, `class_level`, `academic_session`, `received_date`, `id`),
    CONSTRAINT `chk_marksheet_batch_quantity` CHECK (`total_marksheets` > 0),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`received_by_user_id`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `board_marksheet_receipts` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `batch_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `received_by_user_id` INT NULL,
    `received_by_name` VARCHAR(100) NOT NULL,
    `received_by_role` VARCHAR(40) NOT NULL,
    `received_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_marksheet_batch_student` (`batch_id`, `student_id`),
    KEY `idx_marksheet_receipts_school_student` (`school_id`, `student_id`, `received_at`),
    KEY `idx_marksheet_receipts_school_batch` (`school_id`, `batch_id`, `received_at`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`batch_id`) REFERENCES `board_marksheet_batches`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`received_by_user_id`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `board_result_publications` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `batch_id` INT NOT NULL,
    `notice_id` INT NULL,
    `created_by` INT NOT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `published_at` TIMESTAMP NULL,
    UNIQUE KEY `unique_board_result_publication_batch` (`batch_id`),
    KEY `idx_board_result_publications_school` (`school_id`, `published_at`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`batch_id`) REFERENCES `board_marksheet_batches`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`notice_id`) REFERENCES `announcements`(`id`) ON DELETE SET NULL,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE `board_result_candidates` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `publication_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `external_roll_number` VARCHAR(40) NOT NULL,
    `created_by` INT NOT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_board_result_candidate` (`publication_id`, `student_id`),
    UNIQUE KEY `unique_board_external_roll` (`publication_id`, `external_roll_number`),
    KEY `idx_board_result_candidates_school_student` (`school_id`, `student_id`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`publication_id`) REFERENCES `board_result_publications`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE `board_result_entries` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `candidate_id` INT NOT NULL,
    `subject_name` VARCHAR(100) NOT NULL,
    `marks_obtained` DECIMAL(8,2) NOT NULL,
    `total_marks` DECIMAL(8,2) NOT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_board_result_candidate_subject` (`candidate_id`, `subject_name`),
    KEY `idx_board_result_entries_school_candidate` (`school_id`, `candidate_id`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`candidate_id`) REFERENCES `board_result_candidates`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE `student_academic_roll_records` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `grade_level` ENUM('9','10','11','12') NOT NULL,
    `academic_session` VARCHAR(20) NOT NULL,
    `record_type` ENUM('Internal','External') NOT NULL,
    `roll_number` VARCHAR(40) NOT NULL,
    `created_by` INT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_student_academic_roll` (
        `school_id`, `student_id`, `grade_level`, `academic_session`, `record_type`
    ),
    UNIQUE KEY `unique_school_academic_external_roll` (
        `school_id`, `grade_level`, `academic_session`, `record_type`, `roll_number`
    ),
    KEY `idx_academic_roll_lookup` (
        `school_id`, `grade_level`, `academic_session`, `record_type`, `roll_number`
    ),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`created_by`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `parent_whatsapp_consents` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `parent_phone` VARCHAR(20) NOT NULL,
    `consent_status` ENUM('OptedIn','OptedOut') NOT NULL,
    `consent_source` VARCHAR(120) NULL,
    `recorded_by_user_id` INT NULL,
    `recorded_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY `unique_parent_whatsapp_consent` (`school_id`, `student_id`, `parent_phone`),
    KEY `idx_parent_whatsapp_consent_school_status` (`school_id`, `consent_status`, `student_id`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`recorded_by_user_id`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE `whatsapp_fee_reminders` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL,
    `student_id` INT NOT NULL,
    `month_year` CHAR(7) NOT NULL,
    `parent_phone` VARCHAR(20) NOT NULL,
    `status` ENUM('Pending','Sent','Failed') NOT NULL DEFAULT 'Pending',
    `provider_message_id` VARCHAR(120) NULL,
    `error_code` VARCHAR(80) NULL,
    `attempt_count` TINYINT UNSIGNED NOT NULL DEFAULT 1,
    `attempted_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `sent_at` TIMESTAMP NULL,
    `sent_by_user_id` INT NULL,
    UNIQUE KEY `unique_school_student_fee_reminder` (`school_id`, `student_id`, `month_year`),
    KEY `idx_fee_reminders_school_month_status` (`school_id`, `month_year`, `status`, `id`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`sent_by_user_id`) REFERENCES `users`(`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

-- 34. library_books
CREATE TABLE IF NOT EXISTS `library_books` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `school_id` INT NOT NULL DEFAULT 1,
    `isbn` VARCHAR(30) NULL,
    `title` VARCHAR(200) NOT NULL,
    `author` VARCHAR(150) NOT NULL,
    `category` VARCHAR(100) NOT NULL DEFAULT 'General',
    `rack_location` VARCHAR(50) NULL,
    `total_copies` INT NOT NULL DEFAULT 1,
    `available_copies` INT NOT NULL DEFAULT 1,
    `publisher` VARCHAR(150) NULL,
    `published_year` INT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX `idx_book_title` (`title`),
    INDEX `idx_book_category` (`category`),
    FOREIGN KEY (`school_id`) REFERENCES `schools`(`id`) ON DELETE CASCADE,
    INDEX `idx_library_books_school` (`school_id`)
) ENGINE=InnoDB;

-- 35. library_issues
CREATE TABLE IF NOT EXISTS `library_issues` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `book_id` INT NOT NULL,
    `student_id` INT NULL,
    `teacher_id` INT NULL,
    `issue_date` DATE NOT NULL,
    `due_date` DATE NOT NULL,
    `return_date` DATE NULL,
    `fine_amount` DECIMAL(8,2) DEFAULT 0.00,
    `status` ENUM('Issued','Returned','Overdue','Lost') NOT NULL DEFAULT 'Issued',
    `notes` TEXT NULL,
    `issued_by` INT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`book_id`) REFERENCES `library_books`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`student_id`) REFERENCES `students`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`teacher_id`) REFERENCES `teachers`(`id`) ON DELETE CASCADE,
    FOREIGN KEY (`issued_by`) REFERENCES `users`(`id`) ON DELETE SET NULL,
    INDEX `idx_issue_status` (`status`),
    INDEX `idx_issue_student` (`student_id`),
    INDEX `idx_issue_teacher` (`teacher_id`)
) ENGINE=InnoDB;

-- ============================================
-- SAMPLE DATA
-- ============================================

-- Default School
INSERT INTO `schools` (`id`, `name`, `code`, `status`, `contact_email`) VALUES
(1, 'SchoolSync Demo', 'DEMO', 'Active', 'admin@schoolsync.com');

-- Users (passwords are plain text for simplicity - in production use hashing)
INSERT INTO `users` (`school_id`, `username`, `password`, `user_type`, `email`, `phone`, `is_active`, `created_at`) VALUES
(1, 'admin', 'admin123', 'IT_Admin', 'admin@schoolsync.com', '03001111111', 1, NOW()),
(1, 'principal', 'prin123', 'Principal', 'principal@schoolsync.com', '03003333333', 1, NOW()),
(1, 'fa_user', 'fa123', 'FA', 'fa@schoolsync.com', '03004444444', 1, NOW()),
(1, 'teacher1', 'teach123', 'Teacher', 'teacher1@schoolsync.com', '03005555555', 1, NOW()),
(1, 'teacher2', 'teach123', 'Teacher', 'teacher2@schoolsync.com', '03006666666', 1, NOW()),
(1, 'student1', 'stud123', 'Student', 'student1@schoolsync.com', '03007777777', 1, NOW()),
(1, 'student2', 'stud123', 'Student', 'student2@schoolsync.com', '03008888888', 1, NOW()),
(1, 'finance_user', 'finance123', 'Finance', 'finance@schoolsync.com', '03009999999', 1, NOW());

-- Role tables
INSERT INTO `it_admins` (`user_id`, `name`, `phone`, `role`) VALUES
(1, 'System Admin', '03001111111', 'System Administrator');

INSERT INTO `principals` (`user_id`, `name`, `phone`) VALUES
(2, 'Principal Ahmed', '03003333333');

INSERT INTO `fa` (`user_id`, `name`, `phone`) VALUES
(3, 'Faculty Advisor', '03004444444');

INSERT INTO `finance_office` (`school_id`, `user_id`, `name`, `phone`) VALUES
(1, 8, 'Finance Officer', '03009999999');

INSERT INTO `teachers` (`user_id`, `name`, `subject`, `qualification`, `phone`, `email`, `hire_date`) VALUES
(4, 'John Smith', 'Mathematics', 'M.Sc Mathematics', '03005555555', 'teacher1@schoolsync.com', '2020-01-15'),
(5, 'Sarah Johnson', 'Computer Science', 'MCS', '03006666666', 'teacher2@schoolsync.com', '2021-03-20');

INSERT INTO `teacher_payroll_profiles`
    (`school_id`, `teacher_id`, `employment_type`, `monthly_salary`, `annual_leave_days`,
     `deduction_basis`, `working_days_per_month`, `updated_by`) VALUES
(1, 1, 'Permanent', 80000.00, 20, 'PerDay', 22, 1),
(1, 2, 'Contract', 65000.00, 10, 'PerClass', 22, 1);

-- Grades
INSERT INTO `grades` (`name`, `created_by`) VALUES
('Grade 6', 1),
('Grade 7', 1),
('Grade 8', 1),
('Grade 9', 1),
('Grade 10', 1);

-- Sections for Grade 8 (id=3)
INSERT INTO `sections` (`grade_id`, `name`, `capacity`) VALUES
(3, 'A', 40),
(3, 'B', 40),
(3, 'C', 40);

-- Subjects for Grade 8 (id=3)
INSERT INTO `subjects` (`subject_name`, `grade_id`, `type`, `description`) VALUES
('Mathematics', 3, 'Theory', 'Core mathematics including algebra, geometry, and statistics'),
('Computer Science', 3, 'Practical', 'Programming fundamentals and computer literacy'),
('English', 3, 'Theory', 'English language and literature'),
('Urdu', 3, 'Theory', 'Urdu language and literature'),
('Science', 3, 'Theory', 'General science including physics, chemistry, biology');

-- Students (references section_id from sections above)
INSERT INTO `students` (`user_id`, `student_system_id`, `name`, `father_name`, `section_id`, `roll_number`, `dob`, `gender`, `address`, `parent_contact`, `admission_date`, `status`, `verification_status`) VALUES
(6, 'SS-2026-0001', 'Ali Khan', 'Ahmed Khan', 1, '01', '2010-05-15', 'Male', '123 Main St', '03009999999', '2023-08-01', 'Active', 'Verified'),
(7, 'SS-2026-0002', 'Fatima Ali', 'Ali Hassan', 1, '02', '2010-08-22', 'Female', '456 Oak Ave', '03008888888', '2023-08-01', 'Active', 'Verified');

-- Assign teachers to subjects
INSERT INTO `subject_teachers` (`teacher_id`, `subject_id`, `section_id`, `assigned_by`) VALUES
(1, 1, 1, 1),  -- John Smith -> Mathematics Grade 8-A
(1, 1, 2, 1),  -- John Smith -> Mathematics Grade 8-B
(2, 2, 1, 1);  -- Sarah Johnson -> Computer Science Grade 8-A

-- Sample timetable slot
INSERT INTO `timetable` (`section_id`, `subject_id`, `teacher_id`, `day`, `period`, `start_time`, `end_time`, `room_type`) VALUES
(1, 1, 1, 'Monday', 1, '08:00:00', '08:45:00', 'Classroom');

-- Sample assignment
INSERT INTO `assignments` (`title`, `instructions`, `subject_id`, `teacher_id`, `due_date`, `total_marks`) VALUES
('Algebra Homework', 'Complete exercises 1-10 from chapter 3', 1, 1, DATE_ADD(NOW(), INTERVAL 7 DAY), 50);

INSERT INTO `assignment_sections` (`assignment_id`, `section_id`) VALUES
(1, 1);

-- Sample attendance record
INSERT INTO `attendance` (`student_id`, `section_id`, `subject_id`, `teacher_id`, `date`, `status`) VALUES
(1, 1, 1, 1, CURDATE(), 'Present');

-- Sample fee structure
INSERT INTO `fee_structure` (`grade_id`, `amount`, `created_by`) VALUES
(3, 5000.00, 1);
