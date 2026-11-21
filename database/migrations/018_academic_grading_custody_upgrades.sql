CREATE TABLE IF NOT EXISTS school_academic_settings (
    school_id INT PRIMARY KEY,
    kg_to_8_enabled TINYINT(1) NOT NULL DEFAULT 1,
    ssc_enabled TINYINT(1) NOT NULL DEFAULT 1,
    hssc_enabled TINYINT(1) NOT NULL DEFAULT 1,
    affiliated_board VARCHAR(120) NOT NULL DEFAULT 'BISE Sukkur',
    board_registration_format VARCHAR(120) NULL,
    active_academic_session VARCHAR(20) NULL,
    default_internal_scale VARCHAR(40) NOT NULL DEFAULT 'CUSTOM_INTERNAL',
    updated_by INT NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS academic_stream_subject_mappings (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    grade_level ENUM('9','10','11','12') NOT NULL,
    stream_code VARCHAR(60) NOT NULL,
    part ENUM('General','Part-I','Part-II') NOT NULL DEFAULT 'General',
    subject_name VARCHAR(100) NOT NULL,
    subject_type ENUM('Compulsory','Elective','Practical') NOT NULL DEFAULT 'Compulsory',
    is_required TINYINT(1) NOT NULL DEFAULT 1,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_school_stream_subject (
        school_id, grade_level, stream_code, part, subject_name
    ),
    KEY idx_stream_mapping_lookup (school_id, grade_level, stream_code),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS grading_templates (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    code VARCHAR(60) NOT NULL,
    name VARCHAR(120) NOT NULL,
    result_scope ENUM('Internal','External') NOT NULL,
    pass_percentage DECIMAL(5,2) NOT NULL,
    effective_from_year SMALLINT UNSIGNED NOT NULL,
    effective_to_year SMALLINT UNSIGNED NULL,
    applicable_grade_levels VARCHAR(30) NOT NULL DEFAULT '9,10,11,12',
    is_active TINYINT(1) NOT NULL DEFAULT 1,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_school_grading_template (
        school_id, code, result_scope, effective_from_year
    ),
    KEY idx_grading_template_scope (
        school_id, result_scope, is_active, effective_from_year
    ),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS grading_template_grades (
    id INT AUTO_INCREMENT PRIMARY KEY,
    template_id INT NOT NULL,
    school_id INT NOT NULL,
    grade_label VARCHAR(20) NOT NULL,
    grade_point DECIMAL(4,2) NULL,
    minimum_percentage DECIMAL(5,2) NOT NULL,
    maximum_percentage DECIMAL(5,2) NOT NULL,
    is_pass TINYINT(1) NOT NULL DEFAULT 1,
    display_order SMALLINT UNSIGNED NOT NULL,
    UNIQUE KEY unique_template_percentage (template_id, minimum_percentage, maximum_percentage),
    KEY idx_template_grades (template_id, minimum_percentage),
    FOREIGN KEY (template_id) REFERENCES grading_templates(id) ON DELETE CASCADE,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS student_board_profiles (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    student_id INT NOT NULL,
    board_name VARCHAR(120) NOT NULL,
    academic_session VARCHAR(20) NOT NULL,
    grade_level ENUM('9','10','11','12') NOT NULL,
    part ENUM('Part-I','Part-II') NOT NULL,
    board_registration_number VARCHAR(60) NULL,
    board_seat_roll_number VARCHAR(60) NULL,
    exam_group VARCHAR(60) NULL,
    exam_center VARCHAR(150) NULL,
    roll_slip_issued TINYINT(1) NOT NULL DEFAULT 0,
    roll_slip_issued_at DATETIME NULL,
    created_by INT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY unique_student_board_part (
        school_id, student_id, board_name, academic_session, grade_level, part
    ),
    UNIQUE KEY unique_board_registration (
        school_id, board_name, academic_session, board_registration_number
    ),
    UNIQUE KEY unique_board_seat_roll (
        school_id, board_name, academic_session, board_seat_roll_number
    ),
    KEY idx_board_profile_lookup (
        school_id, academic_session, grade_level, board_seat_roll_number
    ),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS board_result_import_batches (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    academic_session VARCHAR(20) NOT NULL,
    class_level ENUM('9','10','11','12') NOT NULL,
    board_name VARCHAR(120) NOT NULL,
    original_filename VARCHAR(255) NOT NULL,
    status ENUM('Preview','Validated','Imported','Rejected') NOT NULL DEFAULT 'Preview',
    total_rows INT UNSIGNED NOT NULL DEFAULT 0,
    valid_rows INT UNSIGNED NOT NULL DEFAULT 0,
    error_rows INT UNSIGNED NOT NULL DEFAULT 0,
    imported_rows INT UNSIGNED NOT NULL DEFAULT 0,
    uploaded_by INT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    imported_at DATETIME NULL,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (uploaded_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS board_result_import_errors (
    id INT AUTO_INCREMENT PRIMARY KEY,
    batch_id INT NOT NULL,
    school_id INT NOT NULL,
    source_row_number INT UNSIGNED NOT NULL,
    lookup_key VARCHAR(80) NULL,
    raw_row TEXT NULL,
    error_message VARCHAR(500) NOT NULL,
    KEY idx_import_error_batch (batch_id, school_id, source_row_number),
    FOREIGN KEY (batch_id) REFERENCES board_result_import_batches(id) ON DELETE CASCADE,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS board_document_items (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    batch_id INT NOT NULL,
    student_id INT NULL,
    gr_number VARCHAR(40) NULL,
    board_roll_number VARCHAR(60) NULL,
    document_type ENUM(
        'Roll Slip',
        'DMC',
        'Pass Certificate / Sanad',
        'Character Certificate',
        'Migration Certificate',
        'Other'
    ) NOT NULL,
    document_status ENUM(
        'Pending from Board',
        'Received in School Office',
        'Issued / Handed Over',
        'Lost',
        'Returned'
    ) NOT NULL DEFAULT 'Pending from Board',
    storage_location VARCHAR(150) NULL,
    received_at DATETIME NULL,
    issued_at DATETIME NULL,
    recipient_type ENUM(
        'Student',
        'Guardian',
        'Authorized Proxy',
        'Self-Signed / Admin Verified'
    ) NULL,
    recipient_name VARCHAR(120) NULL,
    recipient_cnic VARCHAR(30) NULL,
    recipient_contact VARCHAR(30) NULL,
    signature_file_path VARCHAR(255) NULL,
    clerk_verified TINYINT(1) NOT NULL DEFAULT 0,
    issued_by_user_id INT NULL,
    issued_by_name VARCHAR(100) NULL,
    notes VARCHAR(500) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY unique_document_batch_student_type (
        batch_id, student_id, document_type
    ),
    KEY idx_board_document_lookup (
        school_id, batch_id, document_status, board_roll_number
    ),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (batch_id) REFERENCES board_marksheet_batches(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE SET NULL,
    FOREIGN KEY (issued_by_user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;
