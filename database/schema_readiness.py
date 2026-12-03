"""Read-only runtime schema contract. Never applies SQL files or repairs data."""
import re
from pathlib import Path

from config import Config
from database.connection import get_db


class SchemaReadinessError(RuntimeError):
    """A safe, non-secret description of an unavailable/incompatible schema."""


def metadata_text(value):
    """Connector versions can expose binary-collated I_S text as bytearray."""
    return bytes(value).decode('utf-8') if isinstance(value, (bytes, bytearray, memoryview)) else value


# Required tables and critical columns used by the original website/mobile API.
# Keep this independent of the development dump (which must not be deployed).
REQUIRED_COLUMNS = {table: set(columns.split()) for table, columns in {
    'schools': 'id code status subscription_expires_on',
    'school_leave_policies': 'school_id student_fa_threshold_days permanent_teacher_annual_days contract_teacher_annual_days',
    'users': 'id school_id username password user_type is_active is_super_admin',
    'user_roles': 'user_id school_id user_type',
    'activity_log': 'user_id school_id action',
    'grades': 'id school_id name', 'sections': 'id grade_id name',
    'subjects': 'id grade_id subject_name', 'it_admins': 'user_id name',
    'gr_office': 'id user_id', 'principals': 'user_id name', 'fa': 'id user_id',
    'finance_office': 'user_id school_id', 'teachers': 'id user_id school_id',
    'students': 'id user_id school_id section_id status academic_stream gr_number admission_number blood_group emergency_contact_name emergency_contact_phone emergency_relation medical_notes',
    'document_verification': 'id student_id document_path verification_status',
    'subject_teachers': 'id teacher_id subject_id section_id',
    'timetable': 'id teacher_id subject_id section_id day period',
    'school_timetable_days': 'school_id day',
    'school_timetable_periods': 'school_id period start_time end_time',
    'school_timetable_breaks': 'school_id after_period',
    'school_timetable_day_period_counts': 'school_id day period_count',
    'timetable_course_loads': 'assignment_id periods_per_week',
    'teacher_availability': 'school_id teacher_id day period',
    'teacher_availability_submissions': 'school_id teacher_id status',
    'timetable_generation_drafts': 'id school_id status',
    'timetable_draft_slots': 'draft_id section_id subject_id teacher_id',
    'timetable_draft_unplaced': 'draft_id assignment_id',
    'attendance': 'id student_id section_id subject_id teacher_id date status attendance_duration attendance_notes',
    'teacher_attendance': 'id teacher_id date status',
    'assignments': 'id teacher_id subject_id due_date',
    'assignment_sections': 'assignment_id section_id',
    'submissions': 'id assignment_id student_id file_path marks_obtained feedback',
    'homework': 'id teacher_id section_id subject_id total_marks',
    'homework_submissions': 'id homework_id student_id marks_obtained file_path',
    'results': 'id student_id subject_id exam_type marks_obtained total_marks',
    'notifications': 'id user_id is_read',
    'announcements': 'id school_id target_role priority category',
    'fee_structure': 'grade_id amount',
    'student_fees': 'student_id month_year status marked_by_user_id',
    'teacher_payroll_profiles': 'school_id teacher_id monthly_salary',
    'teacher_leave_requests': 'school_id teacher_id status',
    'payroll_runs': 'id school_id month_year',
    'payroll_items': 'id payroll_run_id teacher_id net_salary attendance_present_days attendance_absent_days attendance_late_days attendance_leave_days excess_attendance_days excess_approved_leave_days attendance_deduction_amount approved_leave_deduction_amount',
    'otp_codes': 'id school_id email code expires_at is_used',
    'school_events': 'id school_id start_date end_date',
    'student_conduct_logs': 'id student_id recorded_by',
    'student_certificates': 'id student_id certificate_number certificate_type',
    'student_certificate_receipts': 'student_id certificate_id',
    'student_previous_academic_records': 'id school_id student_id',
    'board_marksheet_batches': 'id school_id class_level document_type storage_location received_quantity',
    'board_marksheet_receipts': 'school_id batch_id student_id',
    'board_result_publications': 'id school_id batch_id published_at',
    'board_result_candidates': 'id school_id publication_id student_id',
    'board_result_entries': 'school_id candidate_id subject_name theory_marks practical_marks marks_obtained total_marks board_grade_gpa grade_label result_status source import_batch_id last_verified_at',
    'student_academic_roll_records': 'school_id student_id',
    'parent_whatsapp_consents': 'school_id student_id consent_status',
    'whatsapp_fee_reminders': 'school_id student_id',
    'library_books': 'id school_id total_copies available_copies',
    'library_issues': 'id book_id status',
    'course_materials': 'id teacher_id subject_id section_id file_path',
    'leave_applications': 'id student_id reviewer_role attachment_path status',
    'exam_schedule': 'id grade_id subject_id exam_date',
    'admission_intake': 'school_id is_open',
    'admission_applications': 'id school_id access_token_hash token_expires_at applied_grade_id academic_stream status',
    'admission_documents': 'id application_id category file_path status',
    'admission_audit_log': 'application_id actor_user_id event_type',
    'school_academic_settings': 'school_id',
    'academic_stream_subject_mappings': 'school_id stream_code',
    'grading_templates': 'school_id code', 'grading_template_grades': 'template_id school_id',
    'student_board_profiles': 'school_id student_id',
    'board_result_import_batches': 'id school_id',
    'board_result_import_errors': 'batch_id school_id',
    'board_document_items': 'school_id batch_id student_id',
}.items()}

REQUIRED_UNIQUE_KEYS = {
    'users': ('school_id', 'username'), 'user_roles': ('user_id', 'user_type'),
    'attendance': ('student_id', 'section_id', 'subject_id', 'date'),
    'submissions': ('assignment_id', 'student_id'),
    'homework_submissions': ('homework_id', 'student_id'),
    'student_fees': ('student_id', 'month_year'),
    'payroll_runs': ('school_id', 'month_year'),
}


def check_schema(connection_factory=None, allow_legacy_otp=False):
    """Only SELECTs metadata, closes/rolls back its connection, raises on failure."""
    if (Config.DB_BACKEND == 'mysql' and Config.DB_HOST not in {'127.0.0.1', 'localhost', '::1'}
            and (not Config.DB_SSL_CA or not Path(Config.DB_SSL_CA).is_file())):
        raise SchemaReadinessError('Verified MySQL TLS requires an existing approved DB_SSL_CA file for a remote server.')
    try:
        conn = (connection_factory or get_db)()
    except Exception:
        raise SchemaReadinessError('Database unavailable during schema readiness check.') from None
    if conn is None:
        raise SchemaReadinessError('Database unavailable during schema readiness check.')
    cursor = None
    stage = 'columns'
    try:
        cursor = conn.cursor(dictionary=True, buffered=True)
        if Config.DB_BACKEND == 'mysql':
            cursor.execute('''SELECT TABLE_NAME AS table_name,COLUMN_NAME AS column_name,
                              DATA_TYPE AS data_type,COLUMN_TYPE AS column_type,
                              CHARACTER_MAXIMUM_LENGTH AS max_length,IS_NULLABLE AS nullable
                              FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE()''')
        else:
            cursor.execute('''SELECT table_name,column_name,data_type,
                              character_maximum_length AS max_length,is_nullable AS nullable
                              FROM information_schema.columns WHERE table_schema=current_schema()''')
        columns = {}
        for raw in cursor.fetchall():
            row = {key: metadata_text(value) for key, value in raw.items()}
            columns[row['table_name'], row['column_name']] = row
        stage = 'contract'
        missing = sorted(f'{table}.{column}' for table, names in REQUIRED_COLUMNS.items()
                         for column in names if (table, column) not in columns)
        if missing:
            raise SchemaReadinessError('Schema prerequisites missing: ' + ', '.join(missing))
        otp = columns['otp_codes', 'code']
        if otp['data_type'].lower() not in {'varchar', 'char', 'character varying', 'character'} or (
                otp['max_length'] is None or (not allow_legacy_otp and int(otp['max_length']) < 64) or otp['nullable'] != 'NO'):
            raise SchemaReadinessError('otp_codes.code requires approved migration 020 (NOT NULL character storage >=64).')
        if Config.DB_BACKEND == 'mysql':
            stage = 'role_values'
            roles = {'IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student'}
            for key in (('users', 'user_type'), ('user_roles', 'user_type'), ('announcements', 'target_role')):
                definition = columns[key]['column_type']
                if definition.startswith('enum(') and not roles.issubset(set(re.findall(r"'([^']+)'", definition))):
                    raise SchemaReadinessError(f'{key[0]}.{key[1]} lacks required role values.')
            stage = 'unique_keys'
            cursor.execute('''SELECT TABLE_NAME AS table_name,INDEX_NAME AS index_name,
                              COLUMN_NAME AS column_name
                              FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND NON_UNIQUE=0
                              ORDER BY TABLE_NAME,INDEX_NAME,SEQ_IN_INDEX''')
            indexes = {}
            for raw in cursor.fetchall():
                row = {key: metadata_text(value) for key, value in raw.items()}
                indexes.setdefault((row['table_name'], row['index_name']), set()).add(row['column_name'])
            for table, names in REQUIRED_UNIQUE_KEYS.items():
                if not any(t == table and values == set(names) for (t, _), values in indexes.items()):
                    raise SchemaReadinessError(f'{table} is missing a required uniqueness constraint.')
        return {'status': 'ready', 'contract': 'schoolsync-web-mobile-020'}
    except SchemaReadinessError:
        raise
    except Exception as error:
        raise SchemaReadinessError(f'Database metadata could not be validated ({stage}; {type(error).__name__}); startup is not ready.') from None
    finally:
        try:
            conn.rollback()
            if cursor is not None:
                cursor.close()
            conn.close()
        except Exception:
            raise SchemaReadinessError('Readiness connection cleanup failed; database is not ready.') from None
