CREATE TABLE IF NOT EXISTS student_certificate_receipts (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    student_id INT NOT NULL,
    certificate_id INT NOT NULL,
    received_by_user_id INT NULL,
    received_by_name VARCHAR(100) NOT NULL,
    received_by_role VARCHAR(40) NOT NULL,
    received_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY unique_student_certificate_receipt (certificate_id),
    KEY idx_certificate_receipts_school_student (school_id, student_id, received_at),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
    FOREIGN KEY (certificate_id) REFERENCES student_certificates(id) ON DELETE CASCADE,
    FOREIGN KEY (received_by_user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;
