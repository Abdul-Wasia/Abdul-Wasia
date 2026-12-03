from flask import Flask, render_template, session, request, jsonify, redirect, url_for, flash, Response, abort
import os
import datetime
import csv
import io
import re
import threading
import time
from pathlib import Path
from datetime import timedelta
from config import Config
from development_server import resolve_development_bind
from database.connection import (
    DatabaseOperationError,
    DatabaseUnavailableError,
    query,
    format_time,
    format_time_24,
    hash_password,
)
from routes.auth_routes import login_required

# Import blueprints
from routes.auth_routes import auth_bp
from routes.admin_routes import admin_bp
from routes.fa_routes import fa_bp
from routes.finance_routes import finance_bp
from routes.teacher_routes import teacher_bp
from routes.student_routes import student_bp
from routes.principal_routes import principal_bp
from routes.gr_routes import gr_bp
from routes.admission_routes import admission_bp
from routes.ai_routes import ai_bp
from routes.document_routes import documents_bp, build_whatsapp_link
from routes.notice_routes import notice_bp
from routes.calendar_routes import calendar_bp
from routes.library_routes import library_bp
from routes.api_routes import api_bp
from routes.mobile_routes import mobile_bp
from routes.mobile_admission_routes import mobile_admission_bp
from security.csrf import get_csrf_token, protect_state_changing_request
from database import schema_readiness

app = Flask(__name__, instance_path=os.getenv('SCHOOLSYNC_INSTANCE_PATH') or None)
app.config.from_object(Config)


@app.errorhandler(DatabaseOperationError)
def handle_database_operation_error(error):
    is_unavailable = isinstance(error, DatabaseUnavailableError)
    app.logger.error("Request failed during a database operation")
    status_code = 503 if is_unavailable else 500
    error_code = (
        'database_unavailable'
        if is_unavailable else 'database_operation_failed'
    )
    message = (
        "SchoolSync could not access its database. Please try again shortly."
        if is_unavailable else
        "SchoolSync could not complete this request. Please try again."
    )
    is_api_request = (
        request.is_json
        or request.path.startswith(('/api/', '/ai/', '/notifications'))
        or request.headers.get('X-Requested-With', '').lower() == 'xmlhttprequest'
    )
    if is_api_request:
        return jsonify({
            'success': False,
            'error': error_code,
            'message': message,
        }), status_code

    error_page = f"""<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>SchoolSync request error</title>
<style>
body{{font-family:system-ui,sans-serif;margin:0;padding:2rem;background:#f4f7fb;color:#172033}}
main{{max-width:38rem;margin:10vh auto;background:#fff;padding:2rem;border-radius:1rem;
box-shadow:0 12px 36px #17203318}}h1{{margin-top:0;font-size:1.5rem}}
a{{display:inline-block;margin-top:1rem;color:#175cd3}}
</style></head>
<body><main><h1>SchoolSync could not complete this request</h1>
<p>{message} Your request was not completed. Please wait a moment and retry.</p>
<a href="/">Return to SchoolSync</a></main></body></html>"""

    return Response(
        error_page,
        status=status_code,
        mimetype='text/html',
    )


# Ensure new tables exist
def ensure_schema():
    """Legacy disposable-fixture bootstrap, never a production migration path.

    Retained for existing local fixtures; web workers never call it.
    """
    if Config.DB_BACKEND == 'postgresql':
        # Deployment applies versioned DDL once, never from a web worker.
        return
    if not (Config.DEBUG and Config.DB_HOST in {'127.0.0.1', 'localhost', '::1'}
            and re.fullmatch(r'schoolsync_(?:mobile_test|test_[0-9a-f]+)', Config.DB_NAME)):
        raise RuntimeError('Legacy schema bootstrap is restricted to disposable local test databases. Use python -m database.migrate.')
    required_sql = [
        """CREATE TABLE IF NOT EXISTS course_materials (
            id INT PRIMARY KEY AUTO_INCREMENT,
            teacher_id INT NOT NULL,
            subject_id INT NOT NULL,
            section_id INT NOT NULL,
            title VARCHAR(200) NOT NULL,
            description TEXT,
            material_type ENUM('PDF','Video','Link','Notes','Slides') DEFAULT 'PDF',
            file_path VARCHAR(255),
            external_url VARCHAR(500),
            ai_summary TEXT,
            uploaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (teacher_id) REFERENCES teachers(id),
            FOREIGN KEY (subject_id) REFERENCES subjects(id),
            FOREIGN KEY (section_id) REFERENCES sections(id)
        )""",
        """CREATE TABLE IF NOT EXISTS leave_applications (
            id INT PRIMARY KEY AUTO_INCREMENT,
            student_id INT NOT NULL,
            teacher_id INT,
            from_date DATE NOT NULL,
            to_date DATE NOT NULL,
            reason TEXT NOT NULL,
            reviewer_role ENUM('FA','Principal') NOT NULL DEFAULT 'FA',
            attachment_path VARCHAR(255),
            status ENUM('Pending','Approved','Rejected') DEFAULT 'Pending',
            reviewed_by INT,
            reviewed_at TIMESTAMP NULL,
            response_note TEXT,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (student_id) REFERENCES students(id),
            FOREIGN KEY (teacher_id) REFERENCES teachers(id)
        )""",
        """CREATE TABLE IF NOT EXISTS school_leave_policies (
            school_id INT PRIMARY KEY,
            student_fa_threshold_days SMALLINT UNSIGNED NOT NULL DEFAULT 2,
            permanent_teacher_annual_days SMALLINT UNSIGNED NOT NULL DEFAULT 20,
            contract_teacher_annual_days SMALLINT UNSIGNED NOT NULL DEFAULT 10,
            updated_by INT NULL,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
        )""",
        """CREATE TABLE IF NOT EXISTS exam_schedule (
            id INT PRIMARY KEY AUTO_INCREMENT,
            subject_id INT NOT NULL,
            grade_id INT NOT NULL,
            exam_type ENUM('Quiz','Mid-Term','Final-Term','Assignment') DEFAULT 'Quiz',
            exam_date DATE NOT NULL,
            start_time TIME,
            end_time TIME,
            room VARCHAR(50),
            created_by INT,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (subject_id) REFERENCES subjects(id),
            FOREIGN KEY (grade_id) REFERENCES grades(id),
            FOREIGN KEY (created_by) REFERENCES users(id)
        )""",
        """CREATE TABLE IF NOT EXISTS fee_structure (
            id INT PRIMARY KEY AUTO_INCREMENT,
            grade_id INT NOT NULL,
            month_year VARCHAR(20) NOT NULL,
            amount DECIMAL(10,2) NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY unique_fee_structure (grade_id, month_year),
            FOREIGN KEY (grade_id) REFERENCES grades(id)
        )""",
        """CREATE TABLE IF NOT EXISTS student_fees (
            id INT PRIMARY KEY AUTO_INCREMENT,
            student_id INT NOT NULL,
            month_year VARCHAR(20) NOT NULL,
            amount DECIMAL(10,2) NOT NULL,
            status ENUM('Pending','Paid') DEFAULT 'Pending',
            marked_at TIMESTAMP NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY unique_student_fee (student_id, month_year),
            FOREIGN KEY (student_id) REFERENCES students(id)
        )"""
    ]
    for statement in required_sql:
        query(statement)

    if not query("SHOW COLUMNS FROM leave_applications LIKE 'reviewer_role'", fetch_one=True):
        query(
            "ALTER TABLE leave_applications ADD COLUMN reviewer_role "
            "ENUM('FA','Principal') NOT NULL DEFAULT 'FA' AFTER reason"
        )
    if not query("SHOW COLUMNS FROM leave_applications LIKE 'attachment_path'", fetch_one=True):
        query(
            "ALTER TABLE leave_applications ADD COLUMN attachment_path "
            "VARCHAR(255) NULL AFTER reviewer_role"
        )
    if not query("SHOW COLUMNS FROM attendance LIKE 'attendance_duration'", fetch_one=True):
        query(
            "ALTER TABLE attendance ADD COLUMN attendance_duration "
            "ENUM('FullDay','HalfDay') NOT NULL DEFAULT 'FullDay' AFTER status"
        )
    if not query("SHOW COLUMNS FROM attendance LIKE 'attendance_notes'", fetch_one=True):
        query(
            "ALTER TABLE attendance ADD COLUMN attendance_notes "
            "TEXT NULL AFTER attendance_duration"
        )

    if not query("SHOW COLUMNS FROM schools LIKE 'subscription_expires_on'", fetch_one=True):
        query("ALTER TABLE schools ADD COLUMN subscription_expires_on DATE NULL AFTER status")

    if not query("SHOW COLUMNS FROM otp_codes LIKE 'school_id'", fetch_one=True):
        query("ALTER TABLE otp_codes ADD COLUMN school_id INT NOT NULL DEFAULT 1 AFTER id")

    otp_code_column = query("SHOW COLUMNS FROM otp_codes LIKE 'code'", fetch_one=True)
    if isinstance(otp_code_column, dict) and str(otp_code_column.get('Type', '')).lower() in {
        'varchar(6)', 'char(6)', 'varchar(8)', 'varchar(10)',
    }:
        # Recovery stores SHA-256 digests, never six plaintext digits.
        query("ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(64) NOT NULL")

    if not query("SHOW COLUMNS FROM submissions LIKE 'feedback'", fetch_one=True):
        query("ALTER TABLE submissions ADD COLUMN feedback TEXT NULL AFTER marks_obtained")

    migration_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '002_admission_portal.sql'
    migration_sql = migration_path.read_text(encoding='utf-8')
    migration_sql = '\n'.join(
        line for line in migration_sql.splitlines()
        if not line.lstrip().startswith('--')
    )
    migration_statements = [
        statement.strip()
        for statement in migration_sql.split(';')
        if statement.strip()
    ]
    for statement in migration_statements:
        query(statement)

    # Apply 003 real-world enhancements migration
    mig_003_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '003_realworld_enhancements.sql'
    if mig_003_path.exists():
        mig_003_sql = mig_003_path.read_text(encoding='utf-8')
        mig_003_sql = '\n'.join(
            line for line in mig_003_sql.splitlines()
            if not line.lstrip().startswith('--')
        )
        for statement in mig_003_sql.split(';'):
            if statement.strip():
                query(statement.strip())

    # Apply 004 library system migration
    mig_004_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '004_library_system.sql'
    if mig_004_path.exists():
        mig_004_sql = mig_004_path.read_text(encoding='utf-8')
        mig_004_sql = '\n'.join(
            line for line in mig_004_sql.splitlines()
            if not line.lstrip().startswith('--')
        )
        for statement in mig_004_sql.split(';'):
            if statement.strip():
                query(statement.strip())

    # Scope the admission intake switch per school (migration 006). Apply it
    # only when the column is missing so existing databases upgrade safely.
    if not query("SHOW COLUMNS FROM admission_intake LIKE 'school_id'", fetch_one=True):
        mig_006_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '006_school_scoped_admission_intake.sql'
        if mig_006_path.exists():
            mig_006_sql = mig_006_path.read_text(encoding='utf-8')
            mig_006_sql = '\n'.join(
                line for line in mig_006_sql.splitlines()
                if not line.lstrip().startswith('--')
            )
            for statement in mig_006_sql.split(';'):
                if statement.strip():
                    query(statement.strip())

    # Add emergency and health columns to students if missing
    student_cols = [
        ('blood_group', 'VARCHAR(10) NULL AFTER gender'),
        ('emergency_contact_name', 'VARCHAR(100) NULL AFTER parent_contact'),
        ('emergency_contact_phone', 'VARCHAR(20) NULL AFTER emergency_contact_name'),
        ('emergency_relation', 'VARCHAR(50) NULL AFTER emergency_contact_phone'),
        ('medical_notes', 'TEXT NULL AFTER emergency_relation'),
        ('academic_stream', 'VARCHAR(60) NULL AFTER roll_number')
    ]
    for col_name, col_def in student_cols:
        if not query(f"SHOW COLUMNS FROM students LIKE '{col_name}'", fetch_one=True):
            query(f"ALTER TABLE students ADD COLUMN {col_name} {col_def}")

    # Platform super administrator flag (multi-school management)
    if not query("SHOW COLUMNS FROM users LIKE 'is_super_admin'", fetch_one=True):
        query("ALTER TABLE users ADD COLUMN is_super_admin TINYINT(1) NOT NULL DEFAULT 0 AFTER is_active")

    # Multi-role access assignments for existing and newly created accounts.
    if not query("SHOW TABLES LIKE 'user_roles'", fetch_one=True):
        role_migration_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '010_multi_role_access.sql'
        if not role_migration_path.exists():
            raise FileNotFoundError(f"Required migration not found: {role_migration_path}")
        role_migration_sql = role_migration_path.read_text(encoding='utf-8')
        role_migration_sql = '\n'.join(
            line for line in role_migration_sql.splitlines()
            if not line.lstrip().startswith('--')
        )
        for statement in role_migration_sql.split(';'):
            if statement.strip():
                query(statement.strip())

    user_role_type = query("SHOW COLUMNS FROM user_roles LIKE 'user_type'", fetch_one=True)
    announcement_role_type = query("SHOW COLUMNS FROM announcements LIKE 'target_role'", fetch_one=True)
    legacy_gr_users = query(
        "SELECT id FROM users WHERE user_type = 'GR_Office' AND is_active = 1 LIMIT 1",
        fetch_one=True
    )
    migration_011_needed = bool(
        isinstance(legacy_gr_users, dict)
        or (
            isinstance(user_role_type, dict)
            and 'GR_Office' in str(user_role_type.get('Type', ''))
        )
        or (
            isinstance(announcement_role_type, dict)
            and 'GR_Office' in str(announcement_role_type.get('Type', ''))
        )
    )
    if migration_011_needed:
        role_removal_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '011_remove_gr_role.sql'
        if not role_removal_path.exists():
            raise FileNotFoundError(f"Required migration not found: {role_removal_path}")
        role_removal_sql = role_removal_path.read_text(encoding='utf-8')
        role_removal_sql = '\n'.join(
            line for line in role_removal_sql.splitlines()
            if not line.lstrip().startswith('--')
        )
        for statement in role_removal_sql.split(';'):
            if statement.strip():
                query(statement.strip())

    finance_role_columns = [
        query("SHOW COLUMNS FROM users LIKE 'user_type'", fetch_one=True),
        user_role_type,
        announcement_role_type,
    ]
    finance_tables_present = all(
        query(f"SHOW TABLES LIKE '{table_name}'", fetch_one=True)
        for table_name in (
            'finance_office',
            'teacher_payroll_profiles',
            'teacher_leave_requests',
            'payroll_runs',
            'payroll_items',
        )
    )
    finance_migration_needed = (
        not finance_tables_present
        or any(
            not isinstance(column, dict)
            or "'Finance'" not in str(column.get('Type', ''))
            for column in finance_role_columns
        )
    )
    if finance_migration_needed:
        finance_migration_path = Path(__file__).resolve().parent / 'database' / 'migrations' / '012_finance_payroll.sql'
        if not finance_migration_path.exists():
            raise FileNotFoundError(f"Required migration not found: {finance_migration_path}")
        finance_migration_sql = finance_migration_path.read_text(encoding='utf-8')
        finance_migration_sql = '\n'.join(
            line for line in finance_migration_sql.splitlines()
            if not line.lstrip().startswith('--')
        )
        for statement in finance_migration_sql.split(';'):
            if statement.strip():
                query(statement.strip())

    payroll_detail_columns = [
        ('attendance_present_days', 'SMALLINT UNSIGNED NULL'),
        ('attendance_absent_days', 'SMALLINT UNSIGNED NULL'),
        ('attendance_late_days', 'SMALLINT UNSIGNED NULL'),
        ('attendance_leave_days', 'SMALLINT UNSIGNED NULL'),
        ('excess_attendance_days', 'DECIMAL(6,2) NULL'),
        ('excess_approved_leave_days', 'DECIMAL(6,2) NULL'),
        ('attendance_deduction_amount', 'DECIMAL(12,2) NULL'),
        ('approved_leave_deduction_amount', 'DECIMAL(12,2) NULL'),
    ]
    for column_name, column_definition in payroll_detail_columns:
        if not query(f"SHOW COLUMNS FROM payroll_items LIKE '{column_name}'", fetch_one=True):
            query(
                f"ALTER TABLE payroll_items ADD COLUMN {column_name} {column_definition}"
            )

    if not query("SHOW COLUMNS FROM student_fees LIKE 'marked_by_user_id'", fetch_one=True):
        query("ALTER TABLE student_fees ADD COLUMN marked_by_user_id INT NULL")
        query(
            """ALTER TABLE student_fees
               ADD CONSTRAINT fk_student_fees_marked_by_user
               FOREIGN KEY (marked_by_user_id) REFERENCES users(id) ON DELETE SET NULL"""
        )

    # Record which school an activity happened in. Platform administrators can
    # act inside any school, so the user's home school is not enough.
    if not query("SHOW COLUMNS FROM activity_log LIKE 'school_id'", fetch_one=True):
        query("ALTER TABLE activity_log ADD COLUMN school_id INT NOT NULL DEFAULT 1 AFTER user_id")
        query(
            """UPDATE activity_log al
               JOIN users u ON u.id = al.user_id
               SET al.school_id = u.school_id"""
        )
        query("ALTER TABLE activity_log ADD KEY idx_activity_school_logged (school_id, logged_at)")

    # Add priority and category to announcements if missing
    ann_cols = [
        ('priority', "ENUM('Normal','High','Urgent') NOT NULL DEFAULT 'Normal' AFTER target_role"),
        ('category', "VARCHAR(50) NOT NULL DEFAULT 'General' AFTER priority")
    ]
    for col_name, col_def in ann_cols:
        if not query(f"SHOW COLUMNS FROM announcements LIKE '{col_name}'", fetch_one=True):
            query(f"ALTER TABLE announcements ADD COLUMN {col_name} {col_def}")

    timetable_tables = (
        'school_timetable_days',
        'school_timetable_periods',
        'school_timetable_breaks',
        'timetable_course_loads',
        'teacher_availability',
        'teacher_availability_submissions',
        'timetable_generation_drafts',
        'timetable_draft_slots',
        'timetable_draft_unplaced',
    )
    if not all(
        query(f"SHOW TABLES LIKE '{table_name}'", fetch_one=True)
        for table_name in timetable_tables
    ):
        timetable_migration_path = (
            Path(__file__).resolve().parent
            / 'database'
            / 'migrations'
            / '013_timetable_automation.sql'
        )
        if not timetable_migration_path.exists():
            raise FileNotFoundError(f"Required migration not found: {timetable_migration_path}")
        timetable_migration_sql = timetable_migration_path.read_text(encoding='utf-8')
        for statement in timetable_migration_sql.split(';'):
            if statement.strip():
                query(statement.strip())

    day_period_migration_path = (
        Path(__file__).resolve().parent
        / 'database'
        / 'migrations'
        / '019_timetable_day_period_counts.sql'
    )
    if not day_period_migration_path.exists():
        raise FileNotFoundError(
            f"Required migration not found: {day_period_migration_path}"
        )
    day_period_migration_sql = day_period_migration_path.read_text(
        encoding='utf-8'
    )
    for statement in day_period_migration_sql.split(';'):
        statement = statement.strip()
        if statement:
            query(statement)
    if not query(
        "SHOW TABLES LIKE 'school_timetable_day_period_counts'",
        fetch_one=True
    ):
        raise RuntimeError(
            "Required timetable table is missing: school_timetable_day_period_counts"
        )

    documents_migration_path = (
        Path(__file__).resolve().parent
        / 'database'
        / 'migrations'
        / '014_documents_and_communications.sql'
    )
    if not documents_migration_path.exists():
        raise FileNotFoundError(f"Required migration not found: {documents_migration_path}")
    documents_migration_sql = documents_migration_path.read_text(encoding='utf-8')
    documents_migration_sql = '\n'.join(
        line for line in documents_migration_sql.splitlines()
        if not line.lstrip().startswith('--')
    )
    for statement in documents_migration_sql.split(';'):
        statement = statement.strip()
        if not statement:
            continue
        if statement.startswith('ALTER TABLE student_certificates') and 'MODIFY COLUMN certificate_type' in statement:
            certificate_type = query(
                "SHOW COLUMNS FROM student_certificates LIKE 'certificate_type'",
                fetch_one=True
            )
            column_type = str(certificate_type.get('Type', '')) if isinstance(certificate_type, dict) else ''
            if not all(name in column_type for name in ('Suspension', 'Admission', 'Pass')):
                query(statement)
        elif statement.startswith('ALTER TABLE student_certificates') and 'ADD COLUMN' in statement:
            column_name = statement.partition('ADD COLUMN ')[2].split(' ', 1)[0]
            if not query(
                f"SHOW COLUMNS FROM student_certificates LIKE '{column_name}'",
                fetch_one=True
            ):
                query(statement)
        elif statement.startswith('ALTER TABLE student_certificates') and 'ADD INDEX' in statement:
            index_name = statement.partition('ADD INDEX ')[2].split(' ', 1)[0]
            if not query(
                "SHOW INDEX FROM student_certificates WHERE Key_name = %s",
                (index_name,),
                fetch_one=True
            ):
                query(statement)
        elif statement.startswith('ALTER TABLE students'):
            index_name = statement.partition('ADD INDEX ')[2].split(' ', 1)[0]
            existing_index = query(
                "SHOW INDEX FROM students WHERE Key_name = %s",
                (index_name,),
                fetch_one=True
            )
            if not existing_index:
                query(statement)
        else:
            query(statement)

    for table_name in (
        'board_marksheet_batches',
        'board_marksheet_receipts',
        'parent_whatsapp_consents',
        'whatsapp_fee_reminders',
    ):
        if not query(f"SHOW TABLES LIKE '{table_name}'", fetch_one=True):
            raise RuntimeError(f"Required document workflow table is missing: {table_name}")
    for table_name, index_name in (
        ('students', 'idx_students_school_status_name'),
        ('students', 'idx_students_school_status_roll'),
        ('students', 'idx_students_school_name'),
        ('students', 'idx_students_school_roll'),
        ('student_certificates', 'idx_cert_student_type_issued'),
    ):
        if not query(
            f"SHOW INDEX FROM {table_name} WHERE Key_name = %s",
            (index_name,),
            fetch_one=True
        ):
            raise RuntimeError(f"Required document workflow index is missing: {index_name}")

    certificate_receipts_migration_path = (
        Path(__file__).resolve().parent
        / 'database'
        / 'migrations'
        / '015_student_certificate_receipts.sql'
    )
    if not certificate_receipts_migration_path.exists():
        raise FileNotFoundError(
            f"Required migration not found: {certificate_receipts_migration_path}"
        )
    certificate_receipts_migration = certificate_receipts_migration_path.read_text(
        encoding='utf-8'
    )
    for statement in certificate_receipts_migration.split(';'):
        statement = statement.strip()
        if statement:
            query(statement)
    if not query(
        "SHOW TABLES LIKE 'student_certificate_receipts'",
        fetch_one=True
    ):
        raise RuntimeError("Required document receipt table is missing: student_certificate_receipts")

    previous_records_migration_path = (
        Path(__file__).resolve().parent
        / 'database'
        / 'migrations'
        / '016_student_previous_academic_records.sql'
    )
    if not previous_records_migration_path.exists():
        raise FileNotFoundError(
            f"Required migration not found: {previous_records_migration_path}"
        )
    previous_records_migration = previous_records_migration_path.read_text(
        encoding='utf-8'
    )
    for statement in previous_records_migration.split(';'):
        statement = statement.strip()
        if statement:
            query(statement)
    if not query(
        "SHOW TABLES LIKE 'student_previous_academic_records'",
        fetch_one=True
    ):
        raise RuntimeError(
            "Required previous academic records table is missing: "
            "student_previous_academic_records"
        )

    board_results_migration_path = (
        Path(__file__).resolve().parent
        / 'database'
        / 'migrations'
        / '017_board_exam_results.sql'
    )
    if not board_results_migration_path.exists():
        raise FileNotFoundError(
            f"Required migration not found: {board_results_migration_path}"
        )
    board_results_migration = board_results_migration_path.read_text(
        encoding='utf-8'
    )
    for statement in board_results_migration.split(';'):
        statement = statement.strip()
        if statement:
            query(statement)
    for table_name in (
        'board_result_publications',
        'board_result_candidates',
        'board_result_entries',
        'student_academic_roll_records',
    ):
        if not query(
            f"SHOW TABLES LIKE '{table_name}'",
            fetch_one=True
        ):
            raise RuntimeError(
                f"Required board result table is missing: {table_name}"
            )

    academic_upgrade_migration_path = (
        Path(__file__).resolve().parent
        / 'database'
        / 'migrations'
        / '018_academic_grading_custody_upgrades.sql'
    )
    if not academic_upgrade_migration_path.exists():
        raise FileNotFoundError(
            f"Required migration not found: {academic_upgrade_migration_path}"
        )
    academic_upgrade_migration = academic_upgrade_migration_path.read_text(
        encoding='utf-8'
    )
    for statement in academic_upgrade_migration.split(';'):
        statement = statement.strip()
        if statement:
            query(statement)

    academic_student_columns = [
        ('gr_number', 'VARCHAR(40) NULL AFTER student_system_id'),
        ('admission_number', 'VARCHAR(40) NULL AFTER gr_number'),
    ]
    for col_name, col_def in academic_student_columns:
        if not query(
            f"SHOW COLUMNS FROM students LIKE '{col_name}'",
            fetch_one=True
        ):
            query(f"ALTER TABLE students ADD COLUMN {col_name} {col_def}")

    if not query(
        "SHOW COLUMNS FROM admission_applications LIKE 'academic_stream'",
        fetch_one=True
    ):
        query(
            "ALTER TABLE admission_applications ADD COLUMN academic_stream VARCHAR(60) NULL AFTER applied_grade_id"
        )

    board_entry_columns = [
        ('theory_marks', 'DECIMAL(8,2) NULL AFTER subject_name'),
        ('practical_marks', 'DECIMAL(8,2) NULL AFTER theory_marks'),
        ('board_grade_gpa', 'VARCHAR(30) NULL AFTER total_marks'),
        ('grade_label', 'VARCHAR(20) NULL AFTER board_grade_gpa'),
        ('result_status', "VARCHAR(20) NOT NULL DEFAULT 'Published' AFTER grade_label"),
        ('source', "VARCHAR(20) NOT NULL DEFAULT 'Manual' AFTER result_status"),
        ('import_batch_id', 'INT NULL AFTER source'),
        ('last_verified_at', 'DATETIME NULL AFTER import_batch_id'),
    ]
    for col_name, col_def in board_entry_columns:
        if not query(
            f"SHOW COLUMNS FROM board_result_entries LIKE '{col_name}'",
            fetch_one=True
        ):
            query(
                f"ALTER TABLE board_result_entries ADD COLUMN {col_name} {col_def}"
            )

    batch_custody_columns = [
        ('document_type', "VARCHAR(40) NOT NULL DEFAULT 'DMC' AFTER notes"),
        ('storage_location', 'VARCHAR(150) NULL AFTER document_type'),
        ('received_quantity', 'INT UNSIGNED NULL AFTER storage_location'),
    ]
    for col_name, col_def in batch_custody_columns:
        if not query(
            f"SHOW COLUMNS FROM board_marksheet_batches LIKE '{col_name}'",
            fetch_one=True
        ):
            query(
                f"ALTER TABLE board_marksheet_batches ADD COLUMN {col_name} {col_def}"
            )

    for table_name in (
        'school_academic_settings',
        'academic_stream_subject_mappings',
        'grading_templates',
        'grading_template_grades',
        'student_board_profiles',
        'board_result_import_batches',
        'board_result_import_errors',
        'board_document_items',
    ):
        if not query(
            f"SHOW TABLES LIKE '{table_name}'",
            fetch_one=True
        ):
            raise RuntimeError(
                f"Required academic upgrade table is missing: {table_name}"
            )

    if not query(
        "SHOW COLUMNS FROM results LIKE 'exam_type'",
        fetch_one=True
    ):
        pass
    else:
        query(
            """ALTER TABLE results MODIFY COLUMN exam_type ENUM(
               'Quiz','Assignment','Monthly Test','First Term','Mid-Term',
               'Final-Term','Final Term','Pre-Board / Send-Up','Send-Up'
            ) NOT NULL"""
        )

    if app.config['DEBUG']:
        ensure_demo_finance_account()


def ensure_demo_finance_account():
    demo_school = query(
        "SELECT id FROM schools WHERE UPPER(code) = %s AND status = 'Active'",
        ('DEMO',),
        fetch_one=True
    )
    if not isinstance(demo_school, dict):
        return

    school_id = demo_school['id']
    finance_user = query(
        """SELECT id, user_type FROM users
           WHERE school_id = %s AND username = %s""",
        (school_id, 'finance_user'),
        fetch_one=True
    )
    if not isinstance(finance_user, dict):
        query(
            """INSERT INTO users
               (school_id, username, password, user_type, email, phone, is_active)
               VALUES (%s, %s, %s, 'Finance', %s, %s, 1)""",
            (
                school_id,
                'finance_user',
                hash_password('finance123'),
                'finance@schoolsync.com',
                '03009999999',
            )
        )
        finance_user = query(
            """SELECT id, user_type FROM users
               WHERE school_id = %s AND username = %s""",
            (school_id, 'finance_user'),
            fetch_one=True
        )

    if not isinstance(finance_user, dict) or finance_user.get('user_type') != 'Finance':
        app.logger.warning('Finance demo account setup skipped: finance_user is not a Finance account.')
        return

    query(
        """INSERT IGNORE INTO finance_office (school_id, user_id, name, phone)
           SELECT school_id, id, 'Finance Officer', phone
           FROM users
           WHERE id = %s AND school_id = %s AND user_type = 'Finance'""",
        (finance_user['id'], school_id)
    )
    query(
        """INSERT IGNORE INTO user_roles (user_id, school_id, user_type)
           SELECT id, school_id, 'Finance'
           FROM users
           WHERE id = %s AND school_id = %s AND user_type = 'Finance'""",
        (finance_user['id'], school_id)
    )


_readiness_lock = threading.Lock()
_readiness_checked_at = 0.0
_readiness_target = None


def verify_runtime_schema(force=False):
    """Read-only cache for alternate Flask entrypoints; WSGI always checks cold."""
    global _readiness_checked_at, _readiness_target
    target = (Config.DB_BACKEND, Config.DB_HOST, Config.DB_PORT, Config.DB_NAME, Config.DATABASE_URL)
    with _readiness_lock:
        if not force and _readiness_target == target and time.monotonic() - _readiness_checked_at < 30:
            return {'status': 'ready', 'contract': 'schoolsync-web-mobile-020'}
        _readiness_target = None
        result = schema_readiness.check_schema()
        _readiness_target = target
        _readiness_checked_at = time.monotonic()
        return result


@app.before_request
def require_runtime_schema():
    if app.testing or request.endpoint in {'health_live', 'health_ready'}:
        return None
    try:
        verify_runtime_schema()
    except schema_readiness.SchemaReadinessError:
        app.logger.error('Database/schema readiness failed; no migrations were attempted.')
        if request.path.startswith(('/api/', '/ai/', '/notifications')) or request.is_json:
            return jsonify({'success': False, 'error': 'database_not_ready'}), 503
        return Response('SchoolSync is temporarily unavailable. Database readiness requires operator attention.', status=503, mimetype='text/html')


@app.route('/health/live')
def health_live():
    return jsonify({'status': 'live'})


@app.route('/health/ready')
def health_ready():
    try:
        return jsonify(verify_runtime_schema(force=True))
    except schema_readiness.SchemaReadinessError:
        return jsonify({'status': 'not_ready'}), 503

# Register blueprints
app.register_blueprint(auth_bp)
app.register_blueprint(admin_bp)
app.register_blueprint(fa_bp)
app.register_blueprint(finance_bp)
app.register_blueprint(teacher_bp)
app.register_blueprint(student_bp)
app.register_blueprint(principal_bp)
app.register_blueprint(gr_bp)
app.register_blueprint(admission_bp)
app.register_blueprint(ai_bp)
app.register_blueprint(documents_bp)
app.register_blueprint(notice_bp)
app.register_blueprint(calendar_bp)
app.register_blueprint(library_bp)
app.register_blueprint(api_bp)
app.register_blueprint(mobile_bp)
app.register_blueprint(mobile_admission_bp)

@app.template_filter('format_time')
def template_format_time(val):
    return format_time(val)

@app.template_filter('wa_link')
def template_whatsapp_link(phone, message=''):
    return build_whatsapp_link(phone, message)

# Also expose as a callable global so templates may use wa_link(phone, message)
app.jinja_env.globals['wa_link'] = build_whatsapp_link

@app.before_request
def enforce_csrf_protection():
    return protect_state_changing_request()

@app.context_processor
def inject_csrf_token():
    return {'csrf_token': get_csrf_token}

@app.before_request
def check_session_timeout():
    if request.endpoint == 'static' and request.view_args:
        static_filename = request.view_args.get('filename', '')
        static_file_path = os.path.realpath(os.path.join(app.static_folder, static_filename))
        uploads_root = os.path.realpath(os.path.join(app.static_folder, 'uploads'))
        submissions_root = os.path.realpath(os.path.join(app.static_folder, 'uploads', 'submissions'))
        try:
            within_uploads_root = (
                os.path.commonpath([
                    os.path.normcase(uploads_root),
                    os.path.normcase(static_file_path),
                ]) == os.path.normcase(uploads_root)
            )
            within_submissions_root = (
                os.path.commonpath([
                    os.path.normcase(submissions_root),
                    os.path.normcase(static_file_path),
                ]) == os.path.normcase(submissions_root)
            )
        except ValueError:
            within_uploads_root = False
            within_submissions_root = False

        if within_uploads_root and not within_submissions_root:
            abort(404)
    else:
        within_submissions_root = False

    if within_submissions_root:
        if 'user_id' not in session:
            abort(403)

        filename = os.path.relpath(static_file_path, submissions_root)
        if filename == os.pardir or filename.startswith(os.pardir + os.sep) or os.path.isabs(filename):
            abort(404)
        relative_path = 'uploads/submissions/' + filename.replace(os.sep, '/')

        user_type = session.get('user_type')
        if user_type == 'Teacher':
            teacher = query(
                "SELECT id FROM teachers WHERE user_id = %s AND school_id = %s",
                (session.get('user_id'), session.get('school_id', 1)),
                fetch_one=True
            )
            if not teacher:
                abort(403)
            authorized_file = query(
                """SELECT sub.id
                   FROM submissions sub
                   JOIN assignments a ON a.id = sub.assignment_id
                   JOIN students stu ON stu.id = sub.student_id
                   JOIN assignment_sections acs ON acs.assignment_id = a.id
                       AND acs.section_id = stu.section_id
                   JOIN subject_teachers st ON st.subject_id = a.subject_id
                       AND st.section_id = stu.section_id AND st.teacher_id = a.teacher_id
                   JOIN subjects subj ON subj.id = a.subject_id
                   JOIN grades g ON g.id = subj.grade_id
                   WHERE sub.file_path = %s AND a.teacher_id = %s AND st.teacher_id = %s
                     AND stu.school_id = %s AND g.school_id = %s
                   LIMIT 1""",
                (
                    relative_path, teacher['id'], teacher['id'],
                    session.get('school_id', 1), session.get('school_id', 1)
                ),
                fetch_one=True
            )
            if not authorized_file:
                abort(403)
        elif user_type == 'Student':
            student = query(
                "SELECT id FROM students WHERE user_id = %s AND school_id = %s",
                (session.get('user_id'), session.get('school_id', 1)),
                fetch_one=True
            )
            if not student:
                abort(403)
            authorized_file = query(
                """SELECT id FROM submissions
                   WHERE file_path = %s AND student_id = %s
                   LIMIT 1""",
                (relative_path, student['id']),
                fetch_one=True
            )
            if not authorized_file:
                abort(403)
        else:
            abort(403)

    if 'user_id' in session:
        last_active = session.get('last_active')
        if last_active:
            diff = datetime.datetime.now() - datetime.datetime.fromisoformat(last_active)
            if diff > timedelta(minutes=30):
                session.clear()
                if request.path.startswith('/api/'):
                    return jsonify({'error': 'Session expired due to inactivity. Please sign in.'}), 401
                flash('Session expired due to inactivity. Please login again.', 'warning')
                return redirect(url_for('auth.login'))
        session['last_active'] = datetime.datetime.now().isoformat()

@app.before_request
def enforce_school_expiry():
    if (
        'user_id' not in session
        or session.get('is_super_admin')
        or request.endpoint == 'static'
        or (request.endpoint and request.endpoint.startswith('export_'))
    ):
        return None

    school = query(
        "SELECT subscription_expires_on FROM schools WHERE id = %s",
        (session.get('school_id', 1),),
        fetch_one=True
    )
    expiry_date = school.get('subscription_expires_on') if isinstance(school, dict) else None
    if isinstance(expiry_date, str):
        try:
            expiry_date = datetime.date.fromisoformat(expiry_date)
        except (TypeError, ValueError):
            expiry_date = None
    elif isinstance(expiry_date, datetime.datetime):
        expiry_date = expiry_date.date()

    if isinstance(expiry_date, datetime.date) and expiry_date < datetime.date.today():
        session.clear()
        if request.path.startswith('/api/'):
            return jsonify({'error': 'School access has expired.'}), 401
        flash('This school account has expired. Contact your platform administrator to extend access.', 'warning')
        if request.endpoint == 'auth.login':
            return None
        return redirect(url_for('auth.login'))
    return None

# Context processor
@app.context_processor
def inject_globals():
    def subject_color(name):
        name = name.lower() if name else ''
        if 'math' in name:
            return 'linear-gradient(135deg, #3b82f6, #1d4ed8)'
        elif 'computer' in name or 'cs' in name or 'programming' in name:
            return 'linear-gradient(135deg, #22c55e, #16a34a)'
        elif 'english' in name:
            return 'linear-gradient(135deg, #a855f7, #9333ea)'
        elif 'physics' in name:
            return 'linear-gradient(135deg, #f97316, #ea580c)'
        elif 'urdu' in name:
            return 'linear-gradient(135deg, #ec4899, #db2777)'
        elif 'chemistry' in name:
            return 'linear-gradient(135deg, #06b6d4, #0891b2)'
        elif 'biology' in name:
            return 'linear-gradient(135deg, #84cc16, #65a30d)'
        elif 'science' in name:
            return 'linear-gradient(135deg, #14b8a6, #0d9488)'
        else:
            return 'linear-gradient(135deg, #64748b, #475569)'

    unread_count = 0
    if 'user_id' in session:
        try:
            notif_res = query(
                "SELECT COUNT(*) as count FROM notifications WHERE user_id = %s AND is_read = 0",
                (session['user_id'],),
                fetch_one=True
            )
            if isinstance(notif_res, dict) and notif_res.get('count') is not None:
                unread_count = int(notif_res['count'])
            else:
                unread_count = 0
        except (TypeError, ValueError, AttributeError):
            unread_count = 0

    return {
        'unread_count': unread_count,
        'now': datetime.datetime.now(),
        'session': session,
        'subjectColor': subject_color,
        'format_time': format_time
    }

# Notification API routes
@app.route('/notifications')
def get_notifications():
    if 'user_id' not in session:
        return jsonify([])

    notifications = query(
        "SELECT * FROM notifications WHERE user_id = %s ORDER BY created_at DESC LIMIT 20",
        (session['user_id'],),
        fetch=True
    )
    return jsonify(notifications)

@app.route('/notifications/read/<int:notif_id>', methods=['POST'])
@login_required()
def mark_notification_read(notif_id):
    if 'user_id' not in session:
        return jsonify({'success': False})

    query(
        "UPDATE notifications SET is_read = 1 WHERE id = %s AND user_id = %s",
        (notif_id, session['user_id'])
    )
    return jsonify({'success': True})

@app.route('/notifications/read-all', methods=['POST'])
@login_required()
def mark_all_read():
    if 'user_id' not in session:
        return jsonify({'success': False})

    query(
        "UPDATE notifications SET is_read = 1 WHERE user_id = %s",
        (session['user_id'],)
    )
    return jsonify({'success': True})

# ===== CASCADING DROPDOWN API =====
@app.route('/api/grades')
@login_required()
def api_grades():
    grades = query(
        "SELECT id, name FROM grades WHERE school_id = %s ORDER BY name",
        (session.get('school_id', 1),),
        fetch=True
    )
    return jsonify(grades)

@app.route('/api/sections/<int:grade_id>')
@login_required()
def api_sections_by_grade(grade_id):
    sections = query(
        """SELECT sec.id, sec.name FROM sections sec
           JOIN grades g ON g.id = sec.grade_id
           WHERE sec.grade_id = %s AND g.school_id = %s ORDER BY sec.name""",
        (grade_id, session.get('school_id', 1)),
        fetch=True
    )
    return jsonify(sections)

@app.route('/api/subjects/<int:grade_id>')
@login_required()
def api_subjects_by_grade(grade_id):
    subjects = query(
        """SELECT s.id, s.subject_name FROM subjects s
           JOIN grades g ON g.id = s.grade_id
           WHERE s.grade_id = %s AND g.school_id = %s ORDER BY s.subject_name""",
        (grade_id, session.get('school_id', 1)),
        fetch=True
    )
    return jsonify(subjects)

@app.route('/export/attendance/<int:section_id>/<date>')
@login_required(['IT_Admin','FA','Principal'])
def export_attendance_csv(section_id, date):
    records = query("""
        SELECT s.roll_number, s.name, a.status, a.marked_at
        FROM attendance a
        JOIN students s ON a.student_id = s.id
        WHERE a.section_id=%s AND a.date=%s
          AND s.school_id=%s
        ORDER BY s.roll_number
    """, (section_id, date, session.get('school_id', 1)), fetch=True)

    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(['Roll No','Student Name','Status','Marked At'])
    for r in (records or []):
        writer.writerow([r['roll_number'], r['name'], r['status'], r['marked_at']])

    return Response(
        output.getvalue(),
        mimetype='text/csv',
        headers={'Content-Disposition': f'attachment;filename=attendance_{date}.csv'}
    )

@app.route('/export/results/<int:student_id>')
@login_required(['Student'])
def export_results_csv(student_id):
    student = query(
        "SELECT id, status FROM students WHERE user_id = %s AND school_id = %s",
        (session['user_id'], session.get('school_id', 1)),
        fetch_one=True
    )
    if not student or student['id'] != student_id or student['status'] == 'PendingLogin':
        abort(403)

    results = query("""
        SELECT sub.subject_name, r.exam_type, r.marks_obtained,
               r.total_marks, r.grade, r.exam_date
        FROM results r JOIN subjects sub ON r.subject_id=sub.id
        JOIN grades g ON g.id = sub.grade_id
        WHERE r.student_id=%s AND g.school_id = %s ORDER BY sub.subject_name
    """, (student_id, session.get('school_id', 1)), fetch=True)
    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(['Subject','Exam Type','Marks','Total','Grade','Date'])
    for r in (results or []):
        writer.writerow([r['subject_name'], r['exam_type'], r['marks_obtained'], r['total_marks'], r['grade'], r['exam_date']])
    return Response(output.getvalue(), mimetype='text/csv', headers={'Content-Disposition': 'attachment;filename=results.csv'})

# Root redirect
@app.route('/')
def index():
    if 'user_id' in session:
        if session.get('is_super_admin') and session.get('platform_mode', True):
            return redirect(url_for('admin.schools'))
        redirects = {
            'IT_Admin': 'admin.dashboard',
            'Principal': 'principal.dashboard',
            'Finance': 'finance.dashboard',
            'FA': 'fa.dashboard',
            'Teacher': 'teacher.dashboard',
            'Student': 'student.dashboard'
        }
        return redirect(url_for(redirects.get(session['user_type'], 'auth.login')))
    return redirect(url_for('auth.login'))

if __name__ == '__main__':
    verify_runtime_schema(force=True)
    debug = app.config.get('DEBUG', False)
    host, lan_mode = resolve_development_bind(debug)
    if lan_mode:
        from waitress import serve

        print(f"SchoolSync LAN development server: http://{host}:5000")
        serve(app, host=host, port=5000)
    else:
        app.run(debug=debug, host=host, port=5000)
