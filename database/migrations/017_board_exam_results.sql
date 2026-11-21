CREATE TABLE IF NOT EXISTS board_result_publications (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    batch_id INT NOT NULL,
    notice_id INT NULL,
    created_by INT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    published_at TIMESTAMP NULL,
    UNIQUE KEY unique_board_result_publication_batch (batch_id),
    KEY idx_board_result_publications_school (school_id, published_at),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (batch_id) REFERENCES board_marksheet_batches(id) ON DELETE CASCADE,
    FOREIGN KEY (notice_id) REFERENCES announcements(id) ON DELETE SET NULL,
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS board_result_candidates (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    publication_id INT NOT NULL,
    student_id INT NOT NULL,
    external_roll_number VARCHAR(40) NOT NULL,
    created_by INT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_board_result_candidate (publication_id, student_id),
    UNIQUE KEY unique_board_external_roll (publication_id, external_roll_number),
    KEY idx_board_result_candidates_school_student (school_id, student_id),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (publication_id) REFERENCES board_result_publications(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS board_result_entries (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    candidate_id INT NOT NULL,
    subject_name VARCHAR(100) NOT NULL,
    marks_obtained DECIMAL(8,2) NOT NULL,
    total_marks DECIMAL(8,2) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_board_result_candidate_subject (candidate_id, subject_name),
    KEY idx_board_result_entries_school_candidate (school_id, candidate_id),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (candidate_id) REFERENCES board_result_candidates(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS student_academic_roll_records (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    student_id INT NOT NULL,
    grade_level ENUM('9','10','11','12') NOT NULL,
    academic_session VARCHAR(20) NOT NULL,
    record_type ENUM('Internal','External') NOT NULL,
    roll_number VARCHAR(40) NOT NULL,
    created_by INT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_student_academic_roll (
        school_id, student_id, grade_level, academic_session, record_type
    ),
    UNIQUE KEY unique_school_academic_external_roll (
        school_id, grade_level, academic_session, record_type, roll_number
    ),
    KEY idx_academic_roll_lookup (
        school_id, grade_level, academic_session, record_type, roll_number
    ),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;
