import 'package:sqflite/sqflite.dart';

/// Additive offline schema for the modules that mirror the Flask web app.
///
/// Every statement is idempotent so it can run both for fresh installs and as
/// part of a forward migration without duplicating tables or indexes.
const List<String> paritySchemaStatements = <String>[
  '''
  CREATE TABLE IF NOT EXISTS admission_intake (
    school_id INTEGER PRIMARY KEY REFERENCES schools(id) ON DELETE CASCADE,
    is_open INTEGER NOT NULL DEFAULT 0 CHECK (is_open IN (0, 1)),
    updated_by INTEGER REFERENCES users(id),
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS grades (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (school_id, name)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS sections (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    grade_id INTEGER NOT NULL REFERENCES grades(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    capacity INTEGER NOT NULL DEFAULT 40 CHECK (capacity BETWEEN 1 AND 500),
    UNIQUE (grade_id, name)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS subjects (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    grade_id INTEGER NOT NULL REFERENCES grades(id) ON DELETE CASCADE,
    subject_name TEXT NOT NULL,
    type TEXT NOT NULL DEFAULT 'Theory',
    description TEXT NOT NULL DEFAULT '',
    UNIQUE (grade_id, subject_name)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS announcements (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    body TEXT NOT NULL DEFAULT '',
    priority TEXT NOT NULL DEFAULT 'Normal'
      CHECK (priority IN ('Normal','High','Urgent')),
    audience TEXT NOT NULL DEFAULT 'All'
      CHECK (audience IN ('All','Students','Teachers','Staff')),
    published INTEGER NOT NULL DEFAULT 1,
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS calendar_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    event_date TEXT NOT NULL,
    end_date TEXT,
    event_type TEXT NOT NULL DEFAULT 'Event'
      CHECK (event_type IN ('Event','Holiday','Exam','Meeting')),
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS notifications (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    message TEXT NOT NULL DEFAULT '',
    type TEXT NOT NULL DEFAULT 'General',
    link TEXT,
    created_by INTEGER REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS notification_reads (
    notification_id INTEGER NOT NULL REFERENCES notifications(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    read_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (notification_id, user_id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS assignments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    grade TEXT NOT NULL,
    section TEXT NOT NULL,
    subject TEXT NOT NULL,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    due_date TEXT NOT NULL,
    total_marks INTEGER NOT NULL DEFAULT 100 CHECK (total_marks BETWEEN 1 AND 1000),
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS assignment_submissions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    assignment_id INTEGER NOT NULL REFERENCES assignments(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    content TEXT NOT NULL DEFAULT '',
    file_name TEXT,
    file_path TEXT,
    status TEXT NOT NULL DEFAULT 'Submitted'
      CHECK (status IN ('Submitted','Graded')),
    marks_hundredths INTEGER,
    feedback TEXT NOT NULL DEFAULT '',
    graded_by INTEGER REFERENCES users(id),
    submitted_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    graded_at TEXT,
    UNIQUE (assignment_id, student_user_id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS homework (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    grade TEXT NOT NULL,
    section TEXT NOT NULL,
    subject TEXT NOT NULL,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    due_date TEXT NOT NULL,
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS homework_submissions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    homework_id INTEGER NOT NULL REFERENCES homework(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    content TEXT NOT NULL DEFAULT '',
    file_name TEXT,
    file_path TEXT,
    status TEXT NOT NULL DEFAULT 'Submitted'
      CHECK (status IN ('Submitted','Checked')),
    submitted_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (homework_id, student_user_id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS leave_requests (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    requester_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    requester_role TEXT NOT NULL,
    leave_type TEXT NOT NULL DEFAULT 'Personal',
    start_date TEXT NOT NULL,
    end_date TEXT NOT NULL,
    reason TEXT NOT NULL DEFAULT '',
    attachment_name TEXT,
    attachment_path TEXT,
    status TEXT NOT NULL DEFAULT 'Pending'
      CHECK (status IN ('Pending','Approved','Rejected','Cancelled')),
    reviewed_by INTEGER REFERENCES users(id),
    review_note TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (end_date >= start_date)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS school_leave_policies (
    school_id INTEGER PRIMARY KEY REFERENCES schools(id) ON DELETE CASCADE,
    student_fa_threshold_days INTEGER NOT NULL DEFAULT 2
      CHECK (student_fa_threshold_days BETWEEN 0 AND 366),
    permanent_teacher_annual_days INTEGER NOT NULL DEFAULT 20
      CHECK (permanent_teacher_annual_days BETWEEN 0 AND 366),
    contract_teacher_annual_days INTEGER NOT NULL DEFAULT 10
      CHECK (contract_teacher_annual_days BETWEEN 0 AND 366),
    updated_by INTEGER NOT NULL REFERENCES users(id),
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS library_books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    author TEXT NOT NULL DEFAULT '',
    isbn TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT 'General',
    shelf TEXT NOT NULL DEFAULT '',
    total_copies INTEGER NOT NULL DEFAULT 1 CHECK (total_copies >= 1),
    available_copies INTEGER NOT NULL DEFAULT 1 CHECK (available_copies >= 0),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS library_issues (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    book_id INTEGER NOT NULL REFERENCES library_books(id) ON DELETE CASCADE,
    borrower_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    issued_date TEXT NOT NULL,
    due_date TEXT NOT NULL,
    returned_date TEXT,
    fine_minor INTEGER NOT NULL DEFAULT 0 CHECK (fine_minor >= 0),
    status TEXT NOT NULL DEFAULT 'Issued'
      CHECK (status IN ('Issued','Returned')),
    issued_by INTEGER NOT NULL REFERENCES users(id),
    returned_by INTEGER REFERENCES users(id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS teacher_payroll_profiles (
    teacher_user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    base_salary_minor INTEGER NOT NULL DEFAULT 0 CHECK (base_salary_minor >= 0),
    allowances_minor INTEGER NOT NULL DEFAULT 0 CHECK (allowances_minor >= 0),
    deductions_minor INTEGER NOT NULL DEFAULT 0 CHECK (deductions_minor >= 0),
    employment_type TEXT NOT NULL DEFAULT 'Permanent'
      CHECK (employment_type IN ('Permanent','Contract')),
    annual_leave_days INTEGER NOT NULL DEFAULT 20
      CHECK (annual_leave_days BETWEEN 0 AND 366),
    updated_by INTEGER NOT NULL REFERENCES users(id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS payroll_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    month TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','Paid')),
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (school_id, month)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS payroll_items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    run_id INTEGER NOT NULL REFERENCES payroll_runs(id) ON DELETE CASCADE,
    teacher_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    base_minor INTEGER NOT NULL DEFAULT 0 CHECK (base_minor >= 0),
    allowances_minor INTEGER NOT NULL DEFAULT 0 CHECK (allowances_minor >= 0),
    deductions_minor INTEGER NOT NULL DEFAULT 0 CHECK (deductions_minor >= 0),
    net_minor INTEGER NOT NULL DEFAULT 0 CHECK (net_minor >= 0),
    status TEXT NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending','Paid')),
    paid_at TEXT,
    UNIQUE (run_id, teacher_user_id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS student_certificates (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    certificate_type TEXT NOT NULL,
    serial_no TEXT NOT NULL,
    issued_date TEXT NOT NULL,
    issued_by INTEGER NOT NULL REFERENCES users(id),
    status TEXT NOT NULL DEFAULT 'Issued' CHECK (status IN ('Issued','Collected')),
    note TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (serial_no)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS student_conduct_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    entry_type TEXT NOT NULL DEFAULT 'Commendation'
      CHECK (entry_type IN ('Commendation','Warning','Incident')),
    title TEXT NOT NULL,
    details TEXT NOT NULL DEFAULT '',
    severity TEXT NOT NULL DEFAULT 'Low'
      CHECK (severity IN ('Low','Medium','High')),
    recorded_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS document_verification (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    document_type TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Pending'
      CHECK (status IN ('Pending','Verified','Rejected')),
    note TEXT NOT NULL DEFAULT '',
    verified_by INTEGER REFERENCES users(id),
    verified_at TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS board_result_batches (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    batch_name TEXT NOT NULL,
    exam_type TEXT NOT NULL DEFAULT 'Final-Term',
    grade TEXT NOT NULL DEFAULT '',
    published INTEGER NOT NULL DEFAULT 0,
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (school_id, batch_name)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS board_result_entries (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    batch_id INTEGER NOT NULL REFERENCES board_result_batches(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    subject TEXT NOT NULL,
    marks_hundredths INTEGER NOT NULL DEFAULT 0 CHECK (marks_hundredths >= 0),
    total_hundredths INTEGER NOT NULL DEFAULT 10000
      CHECK (total_hundredths BETWEEN 1 AND 99999),
    grade_letter TEXT NOT NULL DEFAULT '',
    CHECK (marks_hundredths <= total_hundredths),
    UNIQUE (batch_id, student_user_id, subject)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS parent_communication_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    channel TEXT NOT NULL DEFAULT 'WhatsApp'
      CHECK (channel IN ('WhatsApp','SMS','Call')),
    template_type TEXT NOT NULL DEFAULT 'General',
    message TEXT NOT NULL DEFAULT '',
    sent_by INTEGER NOT NULL REFERENCES users(id),
    sent_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS parent_whatsapp_consents (
    student_user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    consented INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS activity_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER REFERENCES schools(id) ON DELETE CASCADE,
    user_id INTEGER REFERENCES users(id),
    action TEXT NOT NULL,
    entity_type TEXT NOT NULL DEFAULT '',
    entity_id INTEGER,
    details TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS teacher_availability (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    teacher_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day TEXT NOT NULL
      CHECK (day IN ('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')),
    start_minute INTEGER NOT NULL CHECK (start_minute BETWEEN 0 AND 1439),
    end_minute INTEGER NOT NULL CHECK (end_minute BETWEEN 1 AND 1440),
    note TEXT NOT NULL DEFAULT '',
    CHECK (start_minute < end_minute),
    UNIQUE (teacher_user_id, day, start_minute)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS fee_structures (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    grade TEXT NOT NULL,
    title TEXT NOT NULL,
    amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
    description TEXT NOT NULL DEFAULT '',
    created_by INTEGER NOT NULL REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (school_id, grade, title)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS student_previous_academic_records (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
    student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    previous_school TEXT NOT NULL,
    previous_grade TEXT NOT NULL DEFAULT '',
    academic_year TEXT NOT NULL DEFAULT '',
    record_type TEXT NOT NULL DEFAULT 'Other'
      CHECK (record_type IN ('Subject','Assignment','Result','Attendance','Note','Other')),
    subject_name TEXT NOT NULL DEFAULT '',
    title TEXT NOT NULL,
    record_date TEXT,
    details TEXT NOT NULL DEFAULT '',
    marks_obtained_hundredths INTEGER,
    total_marks_hundredths INTEGER,
    file_name TEXT,
    file_path TEXT,
    created_by INTEGER REFERENCES users(id),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )
  ''',
  'CREATE INDEX IF NOT EXISTS announcements_school ON announcements(school_id, published, id)',
  'CREATE INDEX IF NOT EXISTS calendar_school_date ON calendar_events(school_id, event_date)',
  'CREATE INDEX IF NOT EXISTS notifications_recipient ON notifications(school_id, user_id, id)',
  'CREATE INDEX IF NOT EXISTS assignments_class ON assignments(school_id, grade, section, id)',
  'CREATE INDEX IF NOT EXISTS submissions_assignment ON assignment_submissions(assignment_id, student_user_id)',
  'CREATE INDEX IF NOT EXISTS homework_class ON homework(school_id, grade, section, id)',
  'CREATE INDEX IF NOT EXISTS leave_school_status ON leave_requests(school_id, status, id)',
  'CREATE INDEX IF NOT EXISTS leave_requester ON leave_requests(requester_user_id, id)',
  'CREATE INDEX IF NOT EXISTS library_books_school ON library_books(school_id, title)',
  'CREATE INDEX IF NOT EXISTS library_issues_borrower ON library_issues(school_id, borrower_user_id, status)',
  'CREATE INDEX IF NOT EXISTS payroll_items_run ON payroll_items(run_id, teacher_user_id)',
  'CREATE INDEX IF NOT EXISTS certificates_student ON student_certificates(school_id, student_user_id, id)',
  'CREATE INDEX IF NOT EXISTS conduct_student ON student_conduct_logs(school_id, student_user_id, id)',
  'CREATE INDEX IF NOT EXISTS verification_student ON document_verification(school_id, student_user_id, id)',
  'CREATE INDEX IF NOT EXISTS board_entries_batch ON board_result_entries(batch_id, student_user_id)',
  'CREATE INDEX IF NOT EXISTS parent_logs_student ON parent_communication_logs(school_id, student_user_id, id)',
  'CREATE INDEX IF NOT EXISTS activity_school ON activity_log(school_id, id)',
  'CREATE INDEX IF NOT EXISTS availability_teacher ON teacher_availability(school_id, teacher_user_id, day)',
  'CREATE INDEX IF NOT EXISTS fee_structures_school ON fee_structures(school_id, grade)',
  'CREATE INDEX IF NOT EXISTS previous_records_student ON student_previous_academic_records(school_id, student_user_id, academic_year, record_date, id)',
];

Future<void> applyParitySchema(DatabaseExecutor db) async {
  for (final statement in paritySchemaStatements) {
    await db.execute(statement);
  }
}
