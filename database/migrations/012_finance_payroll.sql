ALTER TABLE users
    MODIFY user_type ENUM('IT_Admin','GR_Office','Principal','Finance','FA','Teacher','Student') NOT NULL;

ALTER TABLE user_roles
    MODIFY user_type ENUM('IT_Admin','Principal','Finance','FA','Teacher','Student') NOT NULL;

ALTER TABLE announcements
    MODIFY target_role ENUM('All','Student','Teacher','FA','Finance','Principal','IT_Admin')
    NOT NULL DEFAULT 'All';

CREATE TABLE IF NOT EXISTS finance_office (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL DEFAULT 1,
    user_id INT NOT NULL UNIQUE,
    name VARCHAR(100) NOT NULL,
    phone VARCHAR(20),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS teacher_payroll_profiles (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    teacher_id INT NOT NULL UNIQUE,
    employment_type ENUM('Permanent','Contract') NOT NULL DEFAULT 'Permanent',
    monthly_salary DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    annual_leave_days SMALLINT UNSIGNED NOT NULL DEFAULT 20,
    deduction_basis ENUM('PerDay','PerHalfDay','PerClass') NOT NULL DEFAULT 'PerDay',
    working_days_per_month TINYINT UNSIGNED NOT NULL DEFAULT 22,
    updated_by INT NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (teacher_id) REFERENCES teachers(id) ON DELETE CASCADE,
    FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS teacher_leave_requests (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    teacher_id INT NOT NULL,
    leave_date DATE NOT NULL,
    leave_type ENUM('FullDay','HalfDay') NOT NULL DEFAULT 'FullDay',
    reason TEXT NOT NULL,
    status ENUM('Pending','Approved','Rejected') NOT NULL DEFAULT 'Pending',
    reviewed_by INT NULL,
    reviewed_at TIMESTAMP NULL,
    review_note TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (teacher_id) REFERENCES teachers(id) ON DELETE CASCADE,
    FOREIGN KEY (reviewed_by) REFERENCES users(id) ON DELETE SET NULL,
    UNIQUE KEY unique_teacher_leave_date (teacher_id, leave_date),
    INDEX idx_teacher_leave_school_date (school_id, leave_date, status)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS payroll_runs (
    id INT AUTO_INCREMENT PRIMARY KEY,
    school_id INT NOT NULL,
    month_year CHAR(7) NOT NULL,
    created_by INT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL,
    UNIQUE KEY unique_school_payroll_month (school_id, month_year)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS payroll_items (
    id INT AUTO_INCREMENT PRIMARY KEY,
    payroll_run_id INT NOT NULL,
    teacher_id INT NOT NULL,
    employment_type ENUM('Permanent','Contract') NOT NULL,
    monthly_salary DECIMAL(12,2) NOT NULL,
    annual_leave_days SMALLINT UNSIGNED NOT NULL,
    leave_used_days DECIMAL(6,2) NOT NULL DEFAULT 0,
    excess_leave_days DECIMAL(6,2) NOT NULL DEFAULT 0,
    classes_missed DECIMAL(8,2) NOT NULL DEFAULT 0,
    deduction_basis ENUM('PerDay','PerHalfDay','PerClass') NOT NULL,
    deduction_amount DECIMAL(12,2) NOT NULL DEFAULT 0,
    net_salary DECIMAL(12,2) NOT NULL DEFAULT 0,
    attendance_present_days SMALLINT UNSIGNED NULL,
    attendance_absent_days SMALLINT UNSIGNED NULL,
    attendance_late_days SMALLINT UNSIGNED NULL,
    attendance_leave_days SMALLINT UNSIGNED NULL,
    excess_attendance_days DECIMAL(6,2) NULL,
    excess_approved_leave_days DECIMAL(6,2) NULL,
    attendance_deduction_amount DECIMAL(12,2) NULL,
    approved_leave_deduction_amount DECIMAL(12,2) NULL,
    FOREIGN KEY (payroll_run_id) REFERENCES payroll_runs(id) ON DELETE CASCADE,
    FOREIGN KEY (teacher_id) REFERENCES teachers(id) ON DELETE CASCADE,
    UNIQUE KEY unique_payroll_teacher (payroll_run_id, teacher_id)
) ENGINE=InnoDB;
