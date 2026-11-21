-- Adds issuance records for the new certificate types, board marksheet
-- intake/collection tracking, WhatsApp parent consent, and fee reminders.

ALTER TABLE student_certificates
    MODIFY COLUMN certificate_type
    ENUM('Bonafide','Character','Transfer','Leaving','Suspension','Admission','Pass')
    NOT NULL DEFAULT 'Bonafide';

ALTER TABLE student_certificates
    ADD COLUMN effective_date DATE NULL AFTER reason;

ALTER TABLE student_certificates
    ADD COLUMN academic_session VARCHAR(20) NULL AFTER effective_date;

ALTER TABLE student_certificates
    ADD COLUMN result_details VARCHAR(255) NULL AFTER academic_session;

ALTER TABLE student_certificates
    ADD INDEX idx_cert_student_type_issued (student_id, certificate_type, issued_date, id);

ALTER TABLE students
    ADD INDEX idx_students_school_status_name (school_id, status, name, id);

ALTER TABLE students
    ADD INDEX idx_students_school_status_roll (school_id, status, roll_number, id);

ALTER TABLE students
    ADD INDEX idx_students_school_name (school_id, name, id);

ALTER TABLE students
    ADD INDEX idx_students_school_roll (school_id, roll_number, id);

CREATE TABLE IF NOT EXISTS board_marksheet_batches (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    board_name VARCHAR(120) NOT NULL,
    academic_session VARCHAR(20) NOT NULL,
    class_level ENUM('9','10','11','12') NOT NULL,
    batch_reference VARCHAR(80) NULL,
    received_date DATE NOT NULL,
    total_marksheets INT UNSIGNED NOT NULL,
    collected_count INT UNSIGNED NOT NULL DEFAULT 0,
    notes VARCHAR(500) NULL,
    received_by_user_id INT NULL,
    received_by_name VARCHAR(100) NOT NULL,
    received_by_role VARCHAR(40) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_school_marksheet_reference (school_id, batch_reference),
    KEY idx_marksheet_batches_school_class_session (school_id, class_level, academic_session, received_date, id),
    CONSTRAINT chk_marksheet_batch_quantity CHECK (total_marksheets > 0),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (received_by_user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS board_marksheet_receipts (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    batch_id INT NOT NULL,
    student_id INT NOT NULL,
    received_by_user_id INT NULL,
    received_by_name VARCHAR(100) NOT NULL,
    received_by_role VARCHAR(40) NOT NULL,
    received_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_marksheet_batch_student (batch_id, student_id),
    KEY idx_marksheet_receipts_school_student (school_id, student_id, received_at),
    KEY idx_marksheet_receipts_school_batch (school_id, batch_id, received_at),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (batch_id) REFERENCES board_marksheet_batches(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (received_by_user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS parent_whatsapp_consents (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    student_id INT NOT NULL,
    parent_phone VARCHAR(20) NOT NULL,
    consent_status ENUM('OptedIn','OptedOut') NOT NULL,
    consent_source VARCHAR(120) NULL,
    recorded_by_user_id INT NULL,
    recorded_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_parent_whatsapp_consent (school_id, student_id, parent_phone),
    KEY idx_parent_whatsapp_consent_school_status (school_id, consent_status, student_id),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (recorded_by_user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS whatsapp_fee_reminders (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    student_id INT NOT NULL,
    month_year CHAR(7) NOT NULL,
    parent_phone VARCHAR(20) NOT NULL,
    status ENUM('Pending','Sent','Failed') NOT NULL DEFAULT 'Pending',
    provider_message_id VARCHAR(120) NULL,
    error_code VARCHAR(80) NULL,
    attempt_count TINYINT UNSIGNED NOT NULL DEFAULT 1,
    attempted_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    sent_at TIMESTAMP NULL,
    sent_by_user_id INT NULL,
    UNIQUE KEY unique_school_student_fee_reminder (school_id, student_id, month_year),
    KEY idx_fee_reminders_school_month_status (school_id, month_year, status, id),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (sent_by_user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;
