CREATE TABLE IF NOT EXISTS school_timetable_days (
    school_id INT NOT NULL,
    day ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    PRIMARY KEY (school_id, day),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS school_timetable_periods (
    school_id INT NOT NULL,
    period TINYINT UNSIGNED NOT NULL,
    label VARCHAR(50) NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    PRIMARY KEY (school_id, period),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS school_timetable_breaks (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    label VARCHAR(50) NOT NULL,
    after_period TINYINT UNSIGNED NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    UNIQUE KEY unique_school_break_after_period (school_id, after_period),
    FOREIGN KEY (school_id, after_period)
        REFERENCES school_timetable_periods(school_id, period) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS timetable_course_loads (
    assignment_id INT PRIMARY KEY,
    periods_per_week TINYINT UNSIGNED NOT NULL,
    updated_by INT NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (assignment_id) REFERENCES subject_teachers(id) ON DELETE CASCADE,
    FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS teacher_availability (
    school_id INT NOT NULL,
    teacher_id INT NOT NULL,
    day ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    period TINYINT UNSIGNED NOT NULL,
    PRIMARY KEY (teacher_id, day, period),
    INDEX idx_teacher_availability_school_day (school_id, day, period),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (teacher_id) REFERENCES teachers(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS teacher_availability_submissions (
    teacher_id INT PRIMARY KEY,
    school_id INT NOT NULL,
    status ENUM('Submitted','Reviewed') NOT NULL DEFAULT 'Submitted',
    submitted_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    reviewed_at TIMESTAMP NULL,
    reviewed_by INT NULL,
    INDEX idx_availability_review_queue (school_id, status, submitted_at),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (teacher_id) REFERENCES teachers(id) ON DELETE CASCADE,
    FOREIGN KEY (reviewed_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS timetable_generation_drafts (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    created_by INT NOT NULL,
    status ENUM('Draft','Published') NOT NULL DEFAULT 'Draft',
    unplaced_count INT UNSIGNED NOT NULL DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    published_at TIMESTAMP NULL,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE CASCADE,
    INDEX idx_timetable_drafts_school_status (school_id, status, created_at)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS timetable_draft_slots (
    id INT AUTO_INCREMENT PRIMARY KEY,
    draft_id INT NOT NULL,
    assignment_id INT NOT NULL,
    occurrence TINYINT UNSIGNED NOT NULL,
    section_id INT NOT NULL,
    subject_id INT NOT NULL,
    teacher_id INT NOT NULL,
    day ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    period TINYINT UNSIGNED NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    room_type ENUM('Classroom','Lab') NOT NULL DEFAULT 'Classroom',
    UNIQUE KEY unique_draft_section_day_period (draft_id, section_id, day, period),
    UNIQUE KEY unique_draft_teacher_day_period (draft_id, teacher_id, day, period),
    UNIQUE KEY unique_draft_assignment_occurrence (draft_id, assignment_id, occurrence),
    FOREIGN KEY (draft_id) REFERENCES timetable_generation_drafts(id) ON DELETE CASCADE,
    FOREIGN KEY (assignment_id) REFERENCES subject_teachers(id) ON DELETE CASCADE,
    FOREIGN KEY (section_id) REFERENCES sections(id) ON DELETE CASCADE,
    FOREIGN KEY (subject_id) REFERENCES subjects(id) ON DELETE CASCADE,
    FOREIGN KEY (teacher_id) REFERENCES teachers(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS timetable_draft_unplaced (
    id INT AUTO_INCREMENT PRIMARY KEY,
    draft_id INT NOT NULL,
    assignment_id INT NOT NULL,
    occurrence TINYINT UNSIGNED NOT NULL,
    reason VARCHAR(255) NOT NULL,
    FOREIGN KEY (draft_id) REFERENCES timetable_generation_drafts(id) ON DELETE CASCADE,
    FOREIGN KEY (assignment_id) REFERENCES subject_teachers(id) ON DELETE CASCADE
) ENGINE=InnoDB;
