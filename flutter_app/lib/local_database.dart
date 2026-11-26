import 'dart:io';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'parity_schema.dart';

const demoPassword = 'Demo123!';
const platformAdminPassword = '15963';
const platformAdminCode = 'PLATFORM';

class _DemoSeedAccount {
  const _DemoSeedAccount({
    required this.username,
    required this.name,
    required this.role,
    this.grade,
    this.section,
    this.slot,
    this.subject,
  });

  final String username;
  final String name;
  final String role;
  final String? grade;
  final String? section;
  final int? slot;
  final String? subject;
}

Future<Map<String, Map<String, String>>> _deriveDemoCredentialChunk(
  List<String> usernames,
) async {
  final kdf = Pbkdf2.hmacSha256(iterations: 120000, bits: 256);
  final random = Random.secure();
  final credentials = <String, Map<String, String>>{};
  for (final username in usernames) {
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await kdf.deriveKeyFromPassword(
      password: demoPassword,
      nonce: salt,
    );
    credentials[username] = {
      'salt': base64UrlEncode(salt),
      'hash': base64UrlEncode(await hash.extractBytes()),
    };
  }
  return credentials;
}

Future<Map<String, Map<String, String>>> _deriveDemoCredentials(
  List<String> usernames,
) async {
  if (usernames.isEmpty) return {};
  final workerCount = min(8, max(1, Platform.numberOfProcessors)).toInt();
  final chunkSize = (usernames.length + workerCount - 1) ~/ workerCount;
  final chunks = <List<String>>[];
  for (var start = 0; start < usernames.length; start += chunkSize) {
    chunks.add(
      usernames.sublist(start, min(start + chunkSize, usernames.length)),
    );
  }
  final results = await Future.wait(
    chunks.map((chunk) => Isolate.run(() => _deriveDemoCredentialChunk(chunk))),
  );
  return {for (final result in results) ...result};
}

class LocalUser {
  const LocalUser({
    required this.id,
    required this.schoolId,
    required this.schoolCode,
    required this.username,
    required this.name,
    required this.role,
    required this.schoolName,
    this.platformAdministratorId,
  });

  final int id;
  final int? schoolId;
  final String schoolCode;
  final String username;
  final String name;
  final String role;
  final String schoolName;
  final int? platformAdministratorId;

  bool get isPlatformAdmin => role == 'Platform_Admin';
}

class LocalDatabase {
  LocalDatabase._(this._db, this._documentsDirectory);

  static const _databaseName = 'schoolsync_flutter.db';
  static const _databaseVersion = 17;
  static const _schoolDays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];
  static const _roles = <String>[
    'IT_Admin',
    'Principal',
    'GR_Office',
    'FA',
    'Teacher',
    'Student',
    'Finance',
  ];
  static const _publicRecordTypes = <String>{
    'Timetable',
    'Assignments',
    'Homework',
    'Announcements',
    'Notifications',
    'Calendar',
    'Library',
    'Courses',
    'Exam Schedule',
  };
  static final _secureRandom = Random.secure();
  static final _passwordKdf = Pbkdf2.hmacSha256(iterations: 120000, bits: 256);
  static const _demoGrades = ['6', '7', '8', '9', '10', '11', '12'];
  static const _demoSections = ['A', 'B'];
  static const _demoSubjects = ['Mathematics', 'Science', 'English', 'Urdu'];
  static const _demoWeeklyPeriods = {
    'Mathematics': 5,
    'Science': 4,
    'English': 3,
    'Urdu': 2,
  };

  final Database _db;
  final String _documentsDirectory;

  static Future<LocalDatabase> open({
    DatabaseFactory? factory,
    String? databasePath,
    String? documentsDirectory,
    bool seedExtendedDemoData = true,
  }) async {
    final selectedFactory = factory ?? databaseFactory;
    final path =
        databasePath ??
        p.join(await selectedFactory.getDatabasesPath(), _databaseName);
    final db = await selectedFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _databaseVersion,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _createSchema,
        onUpgrade: _migrate,
      ),
    );
    final store = LocalDatabase._(
      db,
      documentsDirectory ??
          p.join(await selectedFactory.getDatabasesPath(), 'schoolsync_docs'),
    );
    await store._seedDemoData(seedExtendedDemoData: seedExtendedDemoData);
    return store;
  }

  static Future<void> _createSchema(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE platform_administrators (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        username TEXT NOT NULL UNIQUE,
        full_name TEXT NOT NULL,
        password_salt TEXT NOT NULL,
        password_hash TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1
      )
    ''');
    batch.execute('''
      CREATE TABLE schools (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT '',
        subscription_expires_on TEXT,
        active INTEGER NOT NULL DEFAULT 1
      )
    ''');
    batch.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER REFERENCES schools(id) ON DELETE CASCADE,
        login_school_code TEXT NOT NULL,
        username TEXT NOT NULL,
        full_name TEXT NOT NULL,
        role TEXT NOT NULL CHECK (role IN
          ('IT_Admin','Principal','GR_Office','FA','Teacher','Student','Finance')),
        password_salt TEXT NOT NULL,
        password_hash TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1,
        UNIQUE (login_school_code, username),
        CHECK ((role = 'IT_Admin' AND school_id IS NULL) OR
          (role <> 'IT_Admin' AND school_id IS NOT NULL))
      )
    ''');
    batch.execute('CREATE INDEX users_school_role ON users(school_id, role)');
    batch.execute('''
      CREATE TABLE student_profiles (
        user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        grade TEXT NOT NULL DEFAULT '',
        section TEXT NOT NULL DEFAULT '',
        roll_number TEXT NOT NULL DEFAULT '',
        guardian_name TEXT NOT NULL DEFAULT '',
        guardian_phone TEXT NOT NULL DEFAULT ''
      )
    ''');
    batch.execute('''
      CREATE TABLE teacher_profiles (
        user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        subjects TEXT NOT NULL DEFAULT '',
        assigned_grades TEXT NOT NULL DEFAULT '',
        availability TEXT NOT NULL DEFAULT ''
      )
    ''');
    batch.execute('''
      CREATE TABLE school_records (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        record_type TEXT NOT NULL,
        title TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT '',
        created_by INTEGER NOT NULL REFERENCES users(id),
        owner_user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
        target_grade TEXT,
        target_section TEXT,
        status TEXT NOT NULL DEFAULT 'Open',
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        sync_state TEXT NOT NULL DEFAULT 'local'
          CHECK (sync_state IN ('local','pending','synced','conflict'))
      )
    ''');
    batch.execute('''
      CREATE TABLE attendance_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        grade TEXT NOT NULL,
        section TEXT NOT NULL,
        attendance_date TEXT NOT NULL,
        subject TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL CHECK (status IN ('Present','Absent','Late','Leave')),
        marked_by_user_id INTEGER NOT NULL REFERENCES users(id),
        UNIQUE (school_id, student_user_id, attendance_date)
      )
    ''');
    batch.execute('''
      CREATE TABLE teacher_attendance_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        teacher_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        attendance_date TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('Present','Absent','Late','Leave')),
        notes TEXT NOT NULL DEFAULT '',
        marked_by_user_id INTEGER NOT NULL REFERENCES users(id),
        UNIQUE (school_id, teacher_user_id, attendance_date)
      )
    ''');
    batch.execute('''
      CREATE TABLE school_documents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        grade TEXT NOT NULL,
        section TEXT NOT NULL,
        subject TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        file_name TEXT NOT NULL,
        file_extension TEXT NOT NULL,
        file_path TEXT NOT NULL,
        uploaded_by INTEGER NOT NULL REFERENCES users(id),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      )
    ''');
    batch.execute('''
      CREATE TABLE admission_applications (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        application_ref TEXT NOT NULL,
        applicant_name TEXT NOT NULL,
        guardian_name TEXT NOT NULL,
        guardian_phone TEXT NOT NULL DEFAULT '',
        applied_grade TEXT NOT NULL,
        applied_section TEXT NOT NULL,
        date_of_birth TEXT NOT NULL DEFAULT '',
        gender TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'Pending Review'
          CHECK (status IN
            ('Pending Review','Corrections Requested','Approved','Rejected','Enrolled')),
        review_note TEXT NOT NULL DEFAULT '',
        created_by INTEGER NOT NULL REFERENCES users(id),
        student_user_id INTEGER UNIQUE REFERENCES users(id),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE (school_id, application_ref)
      )
    ''');
    batch.execute(
      'CREATE INDEX admissions_school_status ON admission_applications(school_id, status, id)',
    );
    batch.execute('''
      CREATE TABLE timetable_settings (
        school_id INTEGER PRIMARY KEY REFERENCES schools(id) ON DELETE CASCADE,
        school_start_minute INTEGER NOT NULL CHECK (school_start_minute BETWEEN 0 AND 1439),
        period_duration_minutes INTEGER NOT NULL CHECK (period_duration_minutes BETWEEN 5 AND 180),
        period_count INTEGER NOT NULL CHECK (period_count BETWEEN 1 AND 8),
        break_name TEXT NOT NULL DEFAULT 'Break',
        break_after_period INTEGER,
        break_duration_minutes INTEGER NOT NULL DEFAULT 0,
        school_days TEXT NOT NULL,
        updated_by INTEGER NOT NULL REFERENCES users(id),
        CHECK (break_after_period IS NULL OR
          (break_after_period >= 1 AND break_after_period < period_count)),
        CHECK (break_duration_minutes BETWEEN 0 AND 180)
      )
    ''');
    batch.execute('''
      CREATE TABLE timetable_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        grade TEXT NOT NULL,
        section TEXT NOT NULL,
        day TEXT NOT NULL CHECK (day IN
          ('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')),
        period INTEGER NOT NULL CHECK (period BETWEEN 1 AND 8),
        start_minute INTEGER NOT NULL CHECK (start_minute BETWEEN 0 AND 1439),
        end_minute INTEGER NOT NULL CHECK (end_minute BETWEEN 1 AND 1440),
        subject TEXT NOT NULL,
        teacher_user_id INTEGER NOT NULL REFERENCES users(id),
        room TEXT NOT NULL DEFAULT '',
        created_by INTEGER NOT NULL REFERENCES users(id),
        CHECK (start_minute < end_minute),
        UNIQUE (school_id, day, period, grade, section),
        UNIQUE (school_id, day, period, teacher_user_id)
      )
    ''');
    batch.execute(
      'CREATE INDEX timetable_school_day_period ON timetable_entries(school_id, day, period)',
    );
    batch.execute('''
      CREATE TABLE fee_charges (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        student_user_id INTEGER NOT NULL REFERENCES users(id),
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
        due_date TEXT NOT NULL,
        created_by INTEGER NOT NULL REFERENCES users(id),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE (id, school_id)
      )
    ''');
    batch.execute('''
      CREATE TABLE fee_payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        charge_id INTEGER NOT NULL,
        amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
        payment_date TEXT NOT NULL,
        method TEXT NOT NULL CHECK (method IN ('Cash','Bank','Mobile wallet','Other')),
        reference TEXT NOT NULL DEFAULT '',
        received_by INTEGER NOT NULL REFERENCES users(id),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (charge_id, school_id)
          REFERENCES fee_charges(id, school_id) ON DELETE CASCADE
      )
    ''');
    batch.execute(
      'CREATE INDEX fee_charges_school_student ON fee_charges(school_id, student_user_id, due_date)',
    );
    batch.execute(
      'CREATE INDEX fee_payments_charge ON fee_payments(school_id, charge_id, id)',
    );
    batch.execute('''
      CREATE TABLE course_assignments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        grade TEXT NOT NULL,
        section TEXT NOT NULL,
        subject TEXT NOT NULL,
        teacher_user_id INTEGER NOT NULL REFERENCES users(id),
        weekly_periods INTEGER NOT NULL DEFAULT 1
          CHECK (weekly_periods BETWEEN 1 AND 40),
        updated_by INTEGER NOT NULL REFERENCES users(id),
        UNIQUE (school_id, grade, section, subject)
      )
    ''');
    batch.execute(
      'CREATE INDEX courses_school_teacher ON course_assignments(school_id, teacher_user_id, grade, section)',
    );
    batch.execute('''
      CREATE TABLE exam_results (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        teacher_user_id INTEGER NOT NULL REFERENCES users(id),
        grade TEXT NOT NULL,
        section TEXT NOT NULL,
        subject TEXT NOT NULL,
        exam_type TEXT NOT NULL,
        exam_date TEXT NOT NULL,
        marks_hundredths INTEGER NOT NULL CHECK (marks_hundredths >= 0),
        total_hundredths INTEGER NOT NULL CHECK
          (total_hundredths BETWEEN 1 AND 99999),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        CHECK (marks_hundredths <= total_hundredths),
        UNIQUE (school_id, student_user_id, subject, exam_type, exam_date)
      )
    ''');
    batch.execute(
      'CREATE INDEX exam_results_school_date ON exam_results(school_id, exam_date DESC)',
    );
    batch.execute(
      'CREATE INDEX exam_results_student ON exam_results(school_id, student_user_id, exam_date DESC)',
    );
    batch.execute('''
      CREATE TABLE exam_schedule (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
        grade TEXT NOT NULL,
        subject TEXT NOT NULL,
        exam_type TEXT NOT NULL,
        exam_date TEXT NOT NULL,
        start_minute INTEGER,
        end_minute INTEGER,
        room TEXT NOT NULL DEFAULT '',
        created_by INTEGER NOT NULL REFERENCES users(id),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        CHECK ((start_minute IS NULL AND end_minute IS NULL) OR
          (start_minute IS NOT NULL AND end_minute IS NOT NULL AND
           start_minute BETWEEN 0 AND 1439 AND
           end_minute BETWEEN 1 AND 1440 AND start_minute < end_minute)),
        UNIQUE (school_id, grade, subject, exam_type, exam_date)
      )
    ''');
    batch.execute(
      'CREATE INDEX exam_schedule_school_date ON exam_schedule(school_id, exam_date, start_minute)',
    );
    batch.execute(
      'CREATE INDEX records_school_type ON school_records(school_id, record_type, id)',
    );
    batch.execute(
      'CREATE INDEX records_owner_type ON school_records(owner_user_id, record_type)',
    );
    await batch.commit(noResult: true);
    await applyParitySchema(db);
  }

  static Future<void> _migrate(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    var version = oldVersion;
    if (version < 2) {
      await db.execute('''
        ALTER TABLE school_records ADD COLUMN sync_state TEXT NOT NULL
          DEFAULT 'local'
          CHECK (sync_state IN ('local','pending','synced','conflict'))
      ''');
      version = 2;
    }
    if (version < 3) {
      await db.execute('''
        CREATE TABLE platform_administrators (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          username TEXT NOT NULL UNIQUE,
          full_name TEXT NOT NULL,
          password_salt TEXT NOT NULL,
          password_hash TEXT NOT NULL,
          active INTEGER NOT NULL DEFAULT 1
        )
      ''');
      version = 3;
    }
    if (version < 4) {
      await db.execute('''
        CREATE TABLE attendance_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
          grade TEXT NOT NULL,
          section TEXT NOT NULL,
          attendance_date TEXT NOT NULL,
          subject TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL CHECK (status IN ('Present','Absent','Late','Leave')),
          marked_by_user_id INTEGER NOT NULL REFERENCES users(id),
          UNIQUE (school_id, student_user_id, attendance_date)
        )
      ''');
      await db.execute('''
        CREATE TABLE teacher_attendance_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          teacher_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
          attendance_date TEXT NOT NULL,
          status TEXT NOT NULL CHECK (status IN ('Present','Absent','Late','Leave')),
          notes TEXT NOT NULL DEFAULT '',
          marked_by_user_id INTEGER NOT NULL REFERENCES users(id),
          UNIQUE (school_id, teacher_user_id, attendance_date)
        )
      ''');
      await db.execute('''
        CREATE TABLE school_documents (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          grade TEXT NOT NULL,
          section TEXT NOT NULL,
          subject TEXT NOT NULL DEFAULT '',
          title TEXT NOT NULL,
          description TEXT NOT NULL DEFAULT '',
          file_name TEXT NOT NULL,
          file_extension TEXT NOT NULL,
          file_path TEXT NOT NULL,
          uploaded_by INTEGER NOT NULL REFERENCES users(id),
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        )
      ''');
      await db.execute('''
        UPDATE teacher_profiles SET assigned_grades = '6-A'
        WHERE assigned_grades = 'Grade 6 · Section A'
      ''');
      version = 4;
    }
    if (version < 5) {
      await db.execute(
        'ALTER TABLE school_records ADD COLUMN target_grade TEXT',
      );
      await db.execute(
        'ALTER TABLE school_records ADD COLUMN target_section TEXT',
      );
      version = 5;
    }
    if (version < 6) {
      await db.execute('''
        CREATE TABLE admission_applications (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          application_ref TEXT NOT NULL,
          applicant_name TEXT NOT NULL,
          guardian_name TEXT NOT NULL,
          guardian_phone TEXT NOT NULL DEFAULT '',
          applied_grade TEXT NOT NULL,
          applied_section TEXT NOT NULL,
          date_of_birth TEXT NOT NULL DEFAULT '',
          gender TEXT NOT NULL DEFAULT '',
          address TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL DEFAULT 'Pending Review'
            CHECK (status IN
              ('Pending Review','Corrections Requested','Approved','Rejected','Enrolled')),
          review_note TEXT NOT NULL DEFAULT '',
          created_by INTEGER NOT NULL REFERENCES users(id),
          student_user_id INTEGER UNIQUE REFERENCES users(id),
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          UNIQUE (school_id, application_ref)
        )
      ''');
      await db.execute(
        'CREATE INDEX admissions_school_status ON admission_applications(school_id, status, id)',
      );
      version = 6;
    }
    if (version < 7) {
      await db.execute('''
        CREATE TABLE timetable_settings (
          school_id INTEGER PRIMARY KEY REFERENCES schools(id) ON DELETE CASCADE,
          school_start_minute INTEGER NOT NULL CHECK (school_start_minute BETWEEN 0 AND 1439),
          period_duration_minutes INTEGER NOT NULL CHECK (period_duration_minutes BETWEEN 5 AND 180),
          period_count INTEGER NOT NULL CHECK (period_count BETWEEN 1 AND 8),
          break_name TEXT NOT NULL DEFAULT 'Break',
          break_after_period INTEGER,
          break_duration_minutes INTEGER NOT NULL DEFAULT 0,
          school_days TEXT NOT NULL,
          updated_by INTEGER NOT NULL REFERENCES users(id),
          CHECK (break_after_period IS NULL OR
            (break_after_period >= 1 AND break_after_period < period_count)),
          CHECK (break_duration_minutes BETWEEN 0 AND 180)
        )
      ''');
      await db.execute('''
        CREATE TABLE timetable_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          grade TEXT NOT NULL,
          section TEXT NOT NULL,
          day TEXT NOT NULL CHECK (day IN
            ('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')),
          period INTEGER NOT NULL CHECK (period BETWEEN 1 AND 8),
          start_minute INTEGER NOT NULL CHECK (start_minute BETWEEN 0 AND 1439),
          end_minute INTEGER NOT NULL CHECK (end_minute BETWEEN 1 AND 1440),
          subject TEXT NOT NULL,
          teacher_user_id INTEGER NOT NULL REFERENCES users(id),
          room TEXT NOT NULL DEFAULT '',
          created_by INTEGER NOT NULL REFERENCES users(id),
          CHECK (start_minute < end_minute),
          UNIQUE (school_id, day, period, grade, section),
          UNIQUE (school_id, day, period, teacher_user_id)
        )
      ''');
      await db.execute(
        'CREATE INDEX timetable_school_day_period ON timetable_entries(school_id, day, period)',
      );
      version = 7;
    }
    if (version < 8) {
      await db.execute('''
        CREATE TABLE fee_charges (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          student_user_id INTEGER NOT NULL REFERENCES users(id),
          title TEXT NOT NULL,
          description TEXT NOT NULL DEFAULT '',
          amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
          due_date TEXT NOT NULL,
          created_by INTEGER NOT NULL REFERENCES users(id),
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          UNIQUE (id, school_id)
        )
      ''');
      await db.execute('''
        CREATE TABLE fee_payments (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          charge_id INTEGER NOT NULL,
          amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
          payment_date TEXT NOT NULL,
          method TEXT NOT NULL CHECK (method IN ('Cash','Bank','Mobile wallet','Other')),
          reference TEXT NOT NULL DEFAULT '',
          received_by INTEGER NOT NULL REFERENCES users(id),
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          FOREIGN KEY (charge_id, school_id)
            REFERENCES fee_charges(id, school_id) ON DELETE CASCADE
        )
      ''');
      await db.execute(
        'CREATE INDEX fee_charges_school_student ON fee_charges(school_id, student_user_id, due_date)',
      );
      await db.execute(
        'CREATE INDEX fee_payments_charge ON fee_payments(school_id, charge_id, id)',
      );
      version = 8;
    }
    if (version < 9) {
      await db.execute('''
        CREATE TABLE course_assignments (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          grade TEXT NOT NULL,
          section TEXT NOT NULL,
          subject TEXT NOT NULL,
          teacher_user_id INTEGER NOT NULL REFERENCES users(id),
          weekly_periods INTEGER NOT NULL DEFAULT 1
            CHECK (weekly_periods BETWEEN 1 AND 40),
          updated_by INTEGER NOT NULL REFERENCES users(id),
          UNIQUE (school_id, grade, section, subject)
        )
      ''');
      await db.execute(
        'CREATE INDEX courses_school_teacher ON course_assignments(school_id, teacher_user_id, grade, section)',
      );
      version = 9;
    }
    if (version < 10) {
      await db.execute('''
        CREATE TABLE exam_results (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          student_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
          teacher_user_id INTEGER NOT NULL REFERENCES users(id),
          grade TEXT NOT NULL,
          section TEXT NOT NULL,
          subject TEXT NOT NULL,
          exam_type TEXT NOT NULL,
          exam_date TEXT NOT NULL,
          marks_hundredths INTEGER NOT NULL CHECK (marks_hundredths >= 0),
          total_hundredths INTEGER NOT NULL CHECK
            (total_hundredths BETWEEN 1 AND 99999),
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          CHECK (marks_hundredths <= total_hundredths),
          UNIQUE (school_id, student_user_id, subject, exam_type, exam_date)
        )
      ''');
      await db.execute(
        'CREATE INDEX exam_results_school_date ON exam_results(school_id, exam_date DESC)',
      );
      await db.execute(
        'CREATE INDEX exam_results_student ON exam_results(school_id, student_user_id, exam_date DESC)',
      );
      version = 10;
    }
    if (version < 11) {
      await db.execute('''
        CREATE TABLE exam_schedule (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE,
          grade TEXT NOT NULL,
          subject TEXT NOT NULL,
          exam_type TEXT NOT NULL,
          exam_date TEXT NOT NULL,
          start_minute INTEGER,
          end_minute INTEGER,
          room TEXT NOT NULL DEFAULT '',
          created_by INTEGER NOT NULL REFERENCES users(id),
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          CHECK ((start_minute IS NULL AND end_minute IS NULL) OR
            (start_minute IS NOT NULL AND end_minute IS NOT NULL AND
             start_minute BETWEEN 0 AND 1439 AND
             end_minute BETWEEN 1 AND 1440 AND start_minute < end_minute)),
          UNIQUE (school_id, grade, subject, exam_type, exam_date)
        )
      ''');
      await db.execute(
        'CREATE INDEX exam_schedule_school_date ON exam_schedule(school_id, exam_date, start_minute)',
      );
      version = 11;
    }
    if (version < 12) {
      await applyParitySchema(db);
      version = 12;
    }
    if (version < 13) {
      await applyParitySchema(db);
      version = 13;
    }
    if (version < 14) {
      await _ensureColumn(db, 'homework_submissions', 'file_name', 'TEXT');
      await _ensureColumn(db, 'homework_submissions', 'file_path', 'TEXT');
      version = 14;
    }
    if (version < 15) {
      await applyParitySchema(db);
      version = 15;
    }
    if (version < 16) {
      await _ensureColumn(db, 'schools', 'subscription_expires_on', 'TEXT');
      version = 16;
    }
    if (version < 17) {
      await applyParitySchema(db);
      await _ensureColumn(
        db,
        'teacher_payroll_profiles',
        'employment_type',
        "TEXT NOT NULL DEFAULT 'Permanent' CHECK (employment_type IN ('Permanent','Contract'))",
      );
      await _ensureColumn(
        db,
        'teacher_payroll_profiles',
        'annual_leave_days',
        'INTEGER NOT NULL DEFAULT 20 CHECK (annual_leave_days BETWEEN 0 AND 366)',
      );
      version = 17;
    }
    if (version != newVersion) {
      throw StateError(
        'No safe SchoolSync database migration from version $version '
        'to $newVersion.',
      );
    }
  }

  static Future<void> _ensureColumn(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (columns.any((row) => row['name'] == column)) return;
    await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  Future<void> _seedDemoData({required bool seedExtendedDemoData}) async {
    await _db.transaction((txn) async {
      final platformRows = await txn.query(
        'platform_administrators',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [1],
      );
      if (platformRows.isEmpty) {
        final salt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
        final hash = await _hashPassword(platformAdminPassword, salt);
        await txn.insert('platform_administrators', {
          'id': 1,
          'username': '1',
          'full_name': 'Platform Administrator',
          'password_salt': base64UrlEncode(salt),
          'password_hash': base64UrlEncode(hash),
        });
      }

      final demoRows = await txn.query(
        'schools',
        columns: ['id'],
        where: 'code = ?',
        whereArgs: ['DEMO'],
        limit: 1,
      );
      if (demoRows.isEmpty) {
        final demoSchool = await txn.insert('schools', {
          'code': 'DEMO',
          'name': 'Oak Hill School',
          'address': 'Oak Hill District · Offline Demo Campus',
        });
        final demoIds = await _seedSchool(txn, demoSchool, 'DEMO');
        await _insertRecord(
          txn,
          schoolId: demoSchool,
          type: 'Notifications',
          title: 'Welcome to SchoolSync',
          details: 'This is a private, on-device demonstration.',
          createdBy: demoIds['admin']!,
          status: 'Unread',
        );
      }
      await _seedAdvancedDemoData(txn);
      await _seedDemoResults(txn);
      if (seedExtendedDemoData) {
        await _seedExtendedDemoData(txn);
      }
    });
  }

  Future<void> _seedAdvancedDemoData(Transaction txn) async {
    final schools = await txn.query(
      'schools',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: ['DEMO'],
      limit: 1,
    );
    if (schools.isEmpty) return;
    final schoolId = schools.first['id']! as int;

    final users = await txn.rawQuery(
      '''
      SELECT u.id, u.username, u.role
      FROM users u
      WHERE u.school_id = ? OR
        (u.role = 'IT_Admin' AND u.login_school_code = 'DEMO')
      ''',
      [schoolId],
    );
    int? idOf(String username) {
      for (final user in users) {
        if (user['username'] == username) return user['id'] as int;
      }
      return null;
    }

    final adminId = idOf('admin');
    final principalId = idOf('principal');
    final teacherId = idOf('teacher1');
    final studentId = idOf('student1');
    if (adminId == null ||
        principalId == null ||
        teacherId == null ||
        studentId == null) {
      return;
    }

    await txn.insert('student_certificates', {
      'school_id': schoolId,
      'student_user_id': studentId,
      'certificate_type': 'Bonafide Certificate',
      'serial_no': 'BON-DEMO-2026-001',
      'issued_date': _today(),
      'issued_by': principalId,
      'status': 'Issued',
      'note': 'Offline demo certificate.',
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    await txn.insert('student_conduct_logs', {
      'school_id': schoolId,
      'student_user_id': studentId,
      'entry_type': 'Commendation',
      'title': 'Excellent classroom participation',
      'details': 'Demonstrated leadership and helped classmates during the Science project.',
      'severity': 'Low',
      'recorded_by': teacherId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    final existingVerification = await txn.query(
      'document_verification',
      where: 'school_id = ? AND student_user_id = ? AND document_type = ?',
      whereArgs: [schoolId, studentId, 'Birth Certificate'],
      limit: 1,
    );
    if (existingVerification.isEmpty) {
      await txn.insert('document_verification', {
        'school_id': schoolId,
        'student_user_id': studentId,
        'document_type': 'Birth Certificate',
        'status': 'Verified',
        'note': 'Demo document verified.',
        'verified_by': principalId,
        'verified_at': _today(),
      });
    }

    await txn.insert('parent_communication_logs', {
      'school_id': schoolId,
      'student_user_id': studentId,
      'channel': 'WhatsApp',
      'template_type': 'Absenteeism',
      'message': 'Demo reminder: your child was absent today. Please contact the school office.',
      'sent_by': teacherId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    await txn.insert('parent_whatsapp_consents', {
      'student_user_id': studentId,
      'school_id': schoolId,
      'consented': 1,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await txn.insert('student_previous_academic_records', {
      'school_id': schoolId,
      'student_user_id': studentId,
      'previous_school': 'Sunrise Public School',
      'previous_grade': '5',
      'academic_year': '2025-2026',
      'record_type': 'Result',
      'subject_name': 'General',
      'title': 'Previous grade promotion record',
      'record_date': '2026-04-10',
      'details': 'Promoted to Grade 6 with satisfactory conduct.',
      'created_by': principalId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    final existingActivity = await txn.query(
      'activity_log',
      where: 'school_id = ? AND action = ?',
      whereArgs: [schoolId, 'Demo data initialized'],
      limit: 1,
    );
    if (existingActivity.isEmpty) {
      await txn.insert('activity_log', {
        'school_id': schoolId,
        'user_id': adminId,
        'action': 'Demo data initialized',
        'entity_type': 'school',
        'entity_id': schoolId,
        'details': 'Offline Demo school advanced records were prepared.',
      });
    }
  }

  Future<void> _seedExtendedDemoData(Transaction txn) async {
    final schools = await txn.query(
      'schools',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: ['DEMO'],
      limit: 1,
    );
    if (schools.isEmpty) return;
    final schoolId = schools.first['id']! as int;
    final existingSeed = await txn.query(
      'activity_log',
      columns: ['id'],
      where: 'school_id = ? AND action = ?',
      whereArgs: [schoolId, 'Extended demo academic data initialized'],
      limit: 1,
    );
    if (existingSeed.isNotEmpty) return;

    final principals = await txn.query(
      'users',
      columns: ['id'],
      where: "school_id = ? AND username = 'principal' AND role = 'Principal'",
      whereArgs: [schoolId],
      limit: 1,
    );
    final baseTeachers = await txn.query(
      'users',
      columns: ['id'],
      where: "school_id = ? AND username = 'teacher1' AND role = 'Teacher'",
      whereArgs: [schoolId],
      limit: 1,
    );
    if (principals.isEmpty || baseTeachers.isEmpty) {
      throw StateError('The built-in DEMO staff accounts are missing.');
    }
    final principalId = principals.first['id']! as int;
    final teacher1Id = baseTeachers.first['id']! as int;

    for (final grade in _demoGrades) {
      final gradeInsertId = await txn.insert('grades', {
        'school_id': schoolId,
        'name': grade,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final gradeRows = await txn.query(
        'grades',
        columns: ['id'],
        where: 'school_id = ? AND name = ?',
        whereArgs: [schoolId, grade],
        limit: 1,
      );
      final gradeId = gradeRows.isNotEmpty
          ? gradeRows.first['id']! as int
          : gradeInsertId;

      for (final section in _demoSections) {
        await txn.insert('sections', {
          'school_id': schoolId,
          'grade_id': gradeId,
          'name': section,
          'capacity': 40,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final subject in _demoSubjects) {
        await txn.insert('subjects', {
          'school_id': schoolId,
          'grade_id': gradeId,
          'subject_name': subject,
          'type': 'Theory',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }

    final pendingStudents = <_DemoSeedAccount>[];
    for (final grade in _demoGrades) {
      for (final section in _demoSections) {
        final roster = await txn.rawQuery(
          '''
          SELECT COUNT(*) AS student_count
          FROM student_profiles p
          JOIN users u ON u.id = p.user_id
          WHERE p.school_id = ? AND p.grade = ? AND p.section = ?
            AND u.role = 'Student' AND u.active = 1
          ''',
          [schoolId, grade, section],
        );
        var studentCount = Sqflite.firstIntValue(roster) ?? 0;
        var slot = studentCount + 1;
        while (studentCount < 12) {
          final baseUsername =
              'demo_student_g${grade}_${section.toLowerCase()}_'
              '${slot.toString().padLeft(2, '0')}';
          var username = baseUsername;
          var suffix = 2;
          var accountRows = await txn.query(
            'users',
            columns: ['id'],
            where: 'login_school_code = ? AND username = ?',
            whereArgs: ['DEMO', username],
            limit: 1,
          );
          while (accountRows.isNotEmpty) {
            username = '${baseUsername}_$suffix';
            suffix++;
            accountRows = await txn.query(
              'users',
              columns: ['id'],
              where: 'login_school_code = ? AND username = ?',
              whereArgs: ['DEMO', username],
              limit: 1,
            );
          }
          pendingStudents.add(
            _DemoSeedAccount(
              username: username,
              name:
                  'Demo Student $grade$section '
                  '${slot.toString().padLeft(2, '0')}',
              role: 'Student',
              grade: grade,
              section: section,
              slot: slot,
            ),
          );
          studentCount++;
          slot++;
        }
      }
    }

    final pendingTeachers = <_DemoSeedAccount>[];
    for (final grade in _demoGrades) {
      for (final subject in _demoSubjects) {
        final subjectSlug = switch (subject) {
          'Mathematics' => 'math',
          'Science' => 'science',
          'English' => 'english',
          _ => 'urdu',
        };
        final baseUsername = 'demo_teacher_g${grade}_$subjectSlug';
        var username = baseUsername;
        var suffix = 2;
        var accountRows = await txn.query(
          'users',
          columns: ['id'],
          where: 'login_school_code = ? AND username = ?',
          whereArgs: ['DEMO', username],
          limit: 1,
        );
        while (accountRows.isNotEmpty) {
          username = '${baseUsername}_$suffix';
          suffix++;
          accountRows = await txn.query(
            'users',
            columns: ['id'],
            where: 'login_school_code = ? AND username = ?',
            whereArgs: ['DEMO', username],
            limit: 1,
          );
        }
        pendingTeachers.add(
          _DemoSeedAccount(
            username: username,
            name: 'Grade $grade $subject Teacher',
            role: 'Teacher',
            grade: grade,
            subject: subject,
          ),
        );
      }
    }

    final credentials = await _deriveDemoCredentials([
      for (final account in [...pendingStudents, ...pendingTeachers])
        account.username,
    ]);
    for (final account in pendingStudents) {
      final credential = credentials[account.username]!;
      final userId = await txn.insert('users', {
        'school_id': schoolId,
        'login_school_code': 'DEMO',
        'username': account.username,
        'full_name': account.name,
        'role': account.role,
        'password_salt': credential['salt'],
        'password_hash': credential['hash'],
      });
      await txn.insert('student_profiles', {
        'user_id': userId,
        'school_id': schoolId,
        'grade': account.grade,
        'section': account.section,
        'roll_number':
            '${account.grade!.padLeft(2, '0')}-${account.section}-'
            '${account.slot!.toString().padLeft(3, '0')}',
        'guardian_name':
            'Demo Guardian ${account.grade}${account.section} ${account.slot}',
        'guardian_phone': '0300-${(1000000 + userId).toString().substring(1)}',
      });
    }

    final seedStudentRows = await txn.rawQuery(
      '''
      SELECT u.id, p.grade, p.section
      FROM users u
      JOIN student_profiles p ON p.user_id = u.id
      WHERE u.school_id = ? AND u.role = 'Student' AND u.active = 1
        AND (
          u.username = 'student1'
          OR substr(u.username, 1, 3) = 'ds_'
          OR substr(u.username, 1, 13) = 'demo_student_'
        )
      ''',
      [schoolId],
    );
    final demoStudentsByGrade = <String, List<Map<String, Object?>>>{};
    for (final student in seedStudentRows) {
      final grade = student['grade']! as String;
      demoStudentsByGrade.putIfAbsent(grade, () => []).add(student);
    }

    final demoTeacherIds = <int>{teacher1Id};
    final teacherIdsByGrade = <String, Map<String, int>>{};
    final classTeacherIds = <String, Map<String, Map<String, int>>>{};
    for (final account in pendingTeachers) {
      final credential = credentials[account.username]!;
      final userId = await txn.insert('users', {
        'school_id': schoolId,
        'login_school_code': 'DEMO',
        'username': account.username,
        'full_name': account.name,
        'role': account.role,
        'password_salt': credential['salt'],
        'password_hash': credential['hash'],
      });
      final grade = account.grade!;
      final subject = account.subject!;
      final assignedClasses = grade == '6' && subject == 'Mathematics'
          ? '6-B'
          : '$grade-A,$grade-B';
      await txn.insert('teacher_profiles', {
        'user_id': userId,
        'school_id': schoolId,
        'subjects': subject,
        'availability': 'Monday-Friday, 08:00-13:00',
        'assigned_grades': assignedClasses,
      });
      teacherIdsByGrade.putIfAbsent(grade, () => {})[subject] = userId;
      demoTeacherIds.add(userId);
    }

    await txn.update(
      'teacher_profiles',
      {'subjects': 'Mathematics'},
      where: "user_id = ? AND subjects = ? AND assigned_grades = '6-A'",
      whereArgs: [teacher1Id, 'Mathematics · Science'],
    );

    for (final grade in _demoGrades) {
      classTeacherIds[grade] = {};
      for (final section in _demoSections) {
        classTeacherIds[grade]![section] = {};
        for (final subject in _demoSubjects) {
          final generatedTeacherId = teacherIdsByGrade[grade]![subject]!;
          final desiredTeacherId =
              grade == '6' && section == 'A' && subject == 'Mathematics'
              ? teacher1Id
              : generatedTeacherId;
          final existingAssignments = await txn.query(
            'course_assignments',
            columns: ['teacher_user_id'],
            where: '''
              school_id = ? AND grade = ? AND section = ? AND subject = ?
            ''',
            whereArgs: [schoolId, grade, section, subject],
            limit: 1,
          );
          var assignedTeacherId = desiredTeacherId;
          if (existingAssignments.isEmpty) {
            await txn.insert('course_assignments', {
              'school_id': schoolId,
              'grade': grade,
              'section': section,
              'subject': subject,
              'teacher_user_id': desiredTeacherId,
              'weekly_periods': _demoWeeklyPeriods[subject],
              'updated_by': principalId,
            });
          } else {
            final currentTeacherId =
                existingAssignments.first['teacher_user_id']! as int;
            final currentTeachers = await txn.query(
              'users',
              columns: ['username'],
              where: 'id = ?',
              whereArgs: [currentTeacherId],
              limit: 1,
            );
            final currentUsername = currentTeachers.isEmpty
                ? ''
                : currentTeachers.first['username']! as String;
            if (currentUsername == 'teacher1' ||
                currentUsername.startsWith('demo_teacher_g')) {
              if (currentTeacherId != desiredTeacherId) {
                await txn.update(
                  'course_assignments',
                  {
                    'teacher_user_id': desiredTeacherId,
                    'weekly_periods': _demoWeeklyPeriods[subject],
                    'updated_by': principalId,
                  },
                  where: '''
                    school_id = ? AND grade = ? AND section = ? AND subject = ?
                  ''',
                  whereArgs: [schoolId, grade, section, subject],
                );
              }
            } else {
              assignedTeacherId = currentTeacherId;
            }
          }
          classTeacherIds[grade]![section]![subject] = assignedTeacherId;
        }
      }
    }

    const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];
    for (final grade in _demoGrades) {
      for (final section in _demoSections) {
        for (
          var weekdayIndex = 0;
          weekdayIndex < weekdays.length;
          weekdayIndex++
        ) {
          for (var period = 1; period <= 4; period++) {
            final subjectIndex = period == 1 && grade == '6' && section == 'A'
                ? 0
                : period == 1 && grade == '6' && section == 'B'
                ? 1 + weekdayIndex % 3
                : (weekdayIndex + period - 1 + (section == 'B' ? 1 : 0)) %
                      _demoSubjects.length;
            final subject = _demoSubjects[subjectIndex];
            final teacherId = classTeacherIds[grade]![section]![subject]!;
            final startMinute = 480 + (period - 1) * 50;
            await txn.insert('timetable_entries', {
              'school_id': schoolId,
              'grade': grade,
              'section': section,
              'day': weekdays[weekdayIndex],
              'period': period,
              'start_minute': startMinute,
              'end_minute': startMinute + 40,
              'subject': subject,
              'teacher_user_id': teacherId,
              'room': 'Room $grade$section',
              'created_by': teacherId,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      }
    }

    final today = DateTime.now();
    final attendanceStart = DateTime(today.year, today.month, today.day - 27);
    for (var offset = 0; offset < 28; offset++) {
      final date = attendanceStart.add(Duration(days: offset));
      if (date.weekday > 5) continue;
      final dateText = _formatDemoDate(date);
      final day = weekdays[date.weekday - 1];
      for (final student in seedStudentRows) {
        final grade = student['grade']! as String;
        final section = student['section']! as String;
        final firstPeriod = await txn.query(
          'timetable_entries',
          columns: ['subject', 'teacher_user_id'],
          where: '''
            school_id = ? AND grade = ? AND section = ? AND day = ? AND period = 1
          ''',
          whereArgs: [schoolId, grade, section, day],
          limit: 1,
        );
        final subject = firstPeriod.isEmpty
            ? 'General'
            : firstPeriod.first['subject']! as String;
        final markedBy = firstPeriod.isEmpty
            ? teacher1Id
            : firstPeriod.first['teacher_user_id']! as int;
        final studentId = student['id']! as int;
        final sample = (studentId + date.day + int.parse(grade)) % 12;
        await txn.insert('attendance_entries', {
          'school_id': schoolId,
          'student_user_id': studentId,
          'grade': grade,
          'section': section,
          'attendance_date': dateText,
          'subject': subject,
          'status': sample == 0
              ? 'Absent'
              : sample == 1
              ? 'Late'
              : 'Present',
          'marked_by_user_id': markedBy,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      for (final teacherId in demoTeacherIds) {
        final sample = (teacherId + date.day) % 9;
        await txn.insert('teacher_attendance_entries', {
          'school_id': schoolId,
          'teacher_user_id': teacherId,
          'attendance_date': dateText,
          'status': sample == 0 ? 'Absent' : 'Present',
          'notes': '',
          'marked_by_user_id': principalId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }

    final internalResultDate = _formatDemoDate(
      DateTime(today.year, today.month, today.day - 35),
    );
    for (final grade in const ['9', '10', '11', '12']) {
      final gradeIndex = _demoGrades.indexOf(grade);
      final students = demoStudentsByGrade[grade] ?? const [];
      for (
        var subjectIndex = 0;
        subjectIndex < _demoSubjects.length;
        subjectIndex++
      ) {
        final subject = _demoSubjects[subjectIndex];
        final teacherId = teacherIdsByGrade[grade]![subject]!;
        final examDate = _formatDemoDate(
          DateTime(
            today.year,
            today.month,
            today.day + 14 + (gradeIndex * 4) + subjectIndex,
          ),
        );
        await txn.insert('exam_schedule', {
          'school_id': schoolId,
          'grade': grade,
          'subject': subject,
          'exam_type': 'Mid-Term',
          'exam_date': examDate,
          'start_minute': 480 + subjectIndex * 60,
          'end_minute': 540 + subjectIndex * 60,
          'room': 'Exam Hall',
          'created_by': principalId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);

        for (final student in students) {
          final studentId = student['id']! as int;
          final marks = 6800 + ((studentId * 127 + subjectIndex * 317) % 3100);
          await txn.insert('exam_results', {
            'school_id': schoolId,
            'student_user_id': studentId,
            'teacher_user_id': teacherId,
            'grade': grade,
            'section': student['section'],
            'subject': subject,
            'exam_type': 'Mid-Term',
            'exam_date': internalResultDate,
            'marks_hundredths': marks,
            'total_hundredths': 10000,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    }

    for (final grade in const ['11', '12']) {
      final batchName = 'Grade $grade External Board ${today.year}';
      await txn.insert('board_result_batches', {
        'school_id': schoolId,
        'batch_name': batchName,
        'exam_type': 'External Board',
        'grade': grade,
        'published': 1,
        'created_by': principalId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final batches = await txn.query(
        'board_result_batches',
        columns: ['id'],
        where: 'school_id = ? AND batch_name = ?',
        whereArgs: [schoolId, batchName],
        limit: 1,
      );
      if (batches.isEmpty) {
        throw StateError('The demo board-result batch could not be created.');
      }
      final batchId = batches.first['id']! as int;
      for (final student in demoStudentsByGrade[grade] ?? const []) {
        final studentId = student['id']! as int;
        for (
          var subjectIndex = 0;
          subjectIndex < _demoSubjects.length;
          subjectIndex++
        ) {
          final marks = 6800 + ((studentId * 127 + subjectIndex * 317) % 3100);
          final percent = marks ~/ 100;
          final letter = percent >= 90
              ? 'A'
              : percent >= 80
              ? 'B'
              : percent >= 70
              ? 'C'
              : 'D';
          await txn.insert('board_result_entries', {
            'school_id': schoolId,
            'batch_id': batchId,
            'student_user_id': studentId,
            'subject': _demoSubjects[subjectIndex],
            'marks_hundredths': marks,
            'total_hundredths': 10000,
            'grade_letter': letter,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    }

    await txn.insert('activity_log', {
      'school_id': schoolId,
      'user_id': principalId,
      'action': 'Extended demo academic data initialized',
      'entity_type': 'school',
      'entity_id': schoolId,
      'details': 'Grades 6-12 rosters, subject teachers, attendance, and exams were prepared.',
    });
  }

  String _formatDemoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<void> _seedDemoResults(Transaction txn) async {
    for (final code in const ['DEMO']) {
      final schools = await txn.query(
        'schools',
        columns: ['id'],
        where: 'code = ?',
        whereArgs: [code],
      );
      if (schools.isEmpty) continue;
      final schoolId = schools.first['id']! as int;
      final students = await txn.rawQuery(
        '''
        SELECT u.id, p.grade, p.section
        FROM users u JOIN student_profiles p ON p.user_id = u.id
        WHERE u.school_id = ? AND u.username = 'student1'
          AND u.role = 'Student' AND u.active = 1
        LIMIT 1
        ''',
        [schoolId],
      );
      if (students.isEmpty) continue;
      final student = students.first;
      final assignments = await txn.rawQuery(
        '''
        SELECT c.subject, c.teacher_user_id
        FROM course_assignments c
        JOIN users t ON t.id = c.teacher_user_id
        WHERE c.school_id = ? AND c.grade = ? AND c.section = ?
          AND t.username = 'teacher1' AND t.role = 'Teacher'
        ORDER BY c.id
        LIMIT 1
        ''',
        [schoolId, student['grade'], student['section']],
      );
      if (assignments.isEmpty) continue;
      final assignment = assignments.first;
      await txn.insert('exam_schedule', {
        'school_id': schoolId,
        'grade': student['grade'],
        'subject': assignment['subject'],
        'exam_type': 'Monthly Test',
        'exam_date': '2026-12-10',
        'start_minute': 480,
        'end_minute': 540,
        'room': 'Exam Hall',
        'created_by': assignment['teacher_user_id'],
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('exam_results', {
        'school_id': schoolId,
        'student_user_id': student['id'],
        'teacher_user_id': assignment['teacher_user_id'],
        'grade': student['grade'],
        'section': student['section'],
        'subject': assignment['subject'],
        'exam_type': 'Monthly Test',
        'exam_date': '2026-10-15',
        'marks_hundredths': 8600,
        'total_hundredths': 10000,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<Map<String, int>> _seedSchool(
    Transaction txn,
    int schoolId,
    String schoolCode,
  ) async {
    final accounts = <(String, String, String)>[
      ('admin', '$schoolCode School Admin', 'IT_Admin'),
      ('principal', '$schoolCode Principal', 'Principal'),
      ('gr_user', '$schoolCode GR Office', 'GR_Office'),
      ('fa_user', '$schoolCode Faculty Advisor', 'FA'),
      ('teacher1', '$schoolCode Teacher', 'Teacher'),
      ('student1', '$schoolCode Student', 'Student'),
      ('finance_user', '$schoolCode Finance', 'Finance'),
    ];
    final ids = <String, int>{};
    for (final (username, name, role) in accounts) {
      ids[username] = await _insertUser(
        txn,
        schoolId: role == 'IT_Admin' ? null : schoolId,
        loginSchoolCode: schoolCode,
        username: username,
        name: name,
        role: role,
      );
    }

    await txn.insert('student_profiles', {
      'user_id': ids['student1'],
      'school_id': schoolId,
      'grade': '6',
      'section': 'A',
      'roll_number': '06-001',
      'guardian_name': 'Demo Guardian',
      'guardian_phone': '0300-0000000',
    });
    await txn.insert('teacher_profiles', {
      'user_id': ids['teacher1'],
      'school_id': schoolId,
      'subjects': 'Mathematics · Science',
      'availability': 'Monday–Thursday, 08:00–13:00',
      'assigned_grades': '6-A',
    });

    final teacher = ids['teacher1']!;
    final student = ids['student1']!;
    final principal = ids['principal']!;
    final finance = ids['finance_user']!;
    await txn.insert('course_assignments', {
      'school_id': schoolId,
      'grade': '6',
      'section': 'A',
      'subject': 'Mathematics',
      'teacher_user_id': teacher,
      'weekly_periods': 5,
      'updated_by': principal,
    });
    await txn.insert('timetable_settings', {
      'school_id': schoolId,
      'school_start_minute': 480,
      'period_duration_minutes': 40,
      'period_count': 6,
      'break_name': 'Break',
      'break_after_period': 4,
      'break_duration_minutes': 20,
      'school_days': jsonEncode(_schoolDays.take(5).toList()),
      'updated_by': principal,
    });
    for (final day in _schoolDays.take(5)) {
      await txn.insert('timetable_entries', {
        'school_id': schoolId,
        'grade': '6',
        'section': 'A',
        'day': day,
        'period': 1,
        'start_minute': 480,
        'end_minute': 520,
        'subject': 'Mathematics',
        'teacher_user_id': teacher,
        'room': 'Room 6A',
        'created_by': teacher,
      });
    }
    final feeId = await txn.insert('fee_charges', {
      'school_id': schoolId,
      'student_user_id': student,
      'title': 'November tuition',
      'description': 'Monthly tuition fee',
      'amount_minor': 500000,
      'due_date': _today(),
      'created_by': finance,
    });
    await txn.insert('fee_payments', {
      'school_id': schoolId,
      'charge_id': feeId,
      'amount_minor': 500000,
      'payment_date': _today(),
      'method': 'Cash',
      'reference': 'DEMO-RECEIPT',
      'received_by': finance,
    });
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Announcements',
      title: 'Welcome to $schoolCode',
      details: 'Your SchoolSync offline school space is ready.',
      createdBy: principal,
      status: 'Published',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Courses',
      title: 'Mathematics',
      details: 'Grade 6 · Section A · $schoolCode Teacher',
      createdBy: principal,
      ownerUserId: student,
      status: 'Active',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Attendance',
      title: 'Today · Mathematics',
      details: 'Grade 6 A · Present',
      createdBy: teacher,
      ownerUserId: student,
      status: 'Present',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Results',
      title: 'Mathematics · Monthly assessment',
      details: '86 / 100 · Grade A',
      createdBy: teacher,
      ownerUserId: student,
      status: 'Published',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Fees',
      title: 'November tuition',
      details: 'PKR 5,000',
      createdBy: finance,
      ownerUserId: student,
      status: 'Paid',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Timetable',
      title: 'Monday · Period 1',
      details: '08:00–08:40 · Mathematics · Grade 6 A',
      createdBy: principal,
      ownerUserId: student,
      status: 'Scheduled',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Assignments',
      title: 'Science · Chapter 2',
      details: 'Read chapter 2 and complete the review questions.',
      createdBy: teacher,
      ownerUserId: student,
      status: 'Open',
    );
    await _insertRecord(
      txn,
      schoolId: schoolId,
      type: 'Leave',
      title: 'Sample leave request',
      details: 'One day · Family commitment',
      createdBy: student,
      ownerUserId: student,
      status: 'Pending',
    );

    // ========================================================================
    // ADDITIONAL DEMO DATA (DEMO school only, for teacher demonstration)
    // ========================================================================
    if (schoolCode == 'DEMO') {
      int? student2;
      final List<Map<String, Object?>> demoStudents = [
        {
          'username': 'ds_aliraza',
          'name': 'Ali Raza',
          'grade': '6',
          'section': 'A',
          'roll': '06-002',
          'phone': '0300-0000001',
        },
        {
          'username': 'ds_saraahmed',
          'name': 'Sara Ahmed',
          'grade': '6',
          'section': 'A',
          'roll': '06-003',
          'phone': '0300-0000002',
        },
        {
          'username': 'ds_usmanali',
          'name': 'Usman Ali',
          'grade': '6',
          'section': 'A',
          'roll': '06-004',
          'phone': '0300-0000003',
        },
        {
          'username': 'ds_zarakhan',
          'name': 'Zara Khan',
          'grade': '6',
          'section': 'A',
          'roll': '06-005',
          'phone': '0300-0000004',
        },
        {
          'username': 'ds_hassanraza',
          'name': 'Hassan Raza',
          'grade': '6',
          'section': 'A',
          'roll': '06-006',
          'phone': '0300-0000005',
        },
        {
          'username': 'ds_fatimakhan',
          'name': 'Fatima Khan',
          'grade': '6',
          'section': 'B',
          'roll': '06-001',
          'phone': '0300-0000006',
        },
        {
          'username': 'ds_ayeshamalik',
          'name': 'Ayesha Malik',
          'grade': '6',
          'section': 'B',
          'roll': '06-002',
          'phone': '0300-0000007',
        },
        {
          'username': 'ds_bilalhussain',
          'name': 'Bilal Hussain',
          'grade': '6',
          'section': 'B',
          'roll': '06-003',
          'phone': '0300-0000008',
        },
        {
          'username': 'ds_noorfatima',
          'name': 'Noor Fatima',
          'grade': '6',
          'section': 'B',
          'roll': '06-004',
          'phone': '0300-0000009',
        },
        {
          'username': 'ds_omarsheikh',
          'name': 'Omar Sheikh',
          'grade': '6',
          'section': 'B',
          'roll': '06-005',
          'phone': '0300-0000010',
        },
        {
          'username': 'ds_hinaqureshi',
          'name': 'Hina Qureshi',
          'grade': '6',
          'section': 'B',
          'roll': '06-006',
          'phone': '0300-0000011',
        },
        {
          'username': 'ds_ahmedmalik',
          'name': 'Ahmed Malik',
          'grade': '7',
          'section': 'A',
          'roll': '07-001',
          'phone': '0300-0000012',
        },
        {
          'username': 'ds_maryamiqbal',
          'name': 'Maryam Iqbal',
          'grade': '7',
          'section': 'A',
          'roll': '07-002',
          'phone': '0300-0000013',
        },
        {
          'username': 'ds_yusufkhan',
          'name': 'Yusuf Khan',
          'grade': '7',
          'section': 'A',
          'roll': '07-003',
          'phone': '0300-0000014',
        },
        {
          'username': 'ds_sanabutt',
          'name': 'Sana Butt',
          'grade': '7',
          'section': 'A',
          'roll': '07-004',
          'phone': '0300-0000015',
        },
        {
          'username': 'ds_imranali',
          'name': 'Imran Ali',
          'grade': '7',
          'section': 'A',
          'roll': '07-005',
          'phone': '0300-0000016',
        },
        {
          'username': 'ds_khadijashah',
          'name': 'Khadija Shah',
          'grade': '7',
          'section': 'A',
          'roll': '07-006',
          'phone': '0300-0000017',
        },
      ];
      for (final s in demoStudents) {
        final uid = await _insertUser(
          txn,
          schoolId: schoolId,
          loginSchoolCode: schoolCode,
          username: s['username']! as String,
          name: s['name']! as String,
          role: 'Student',
        );
        await txn.insert('student_profiles', {
          'user_id': uid,
          'school_id': schoolId,
          'grade': s['grade']! as String,
          'section': s['section']! as String,
          'roll_number': s['roll']! as String,
          'guardian_name': 'Demo Guardian ${s['username']}',
          'guardian_phone': s['phone']! as String,
        });
        if (s['username'] == 'ds_aliraza') {
          student2 = uid;
        }
      }

      // --- Additional course assignments (teacher1 handles all subjects for 6-A, 6-B, 7-A) ---
      for (final section in ['A', 'B']) {
        await txn.insert('course_assignments', {
          'school_id': schoolId,
          'grade': '6',
          'section': section,
          'subject': 'Mathematics',
          'teacher_user_id': teacher,
          'weekly_periods': 5,
          'updated_by': principal,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('course_assignments', {
          'school_id': schoolId,
          'grade': '6',
          'section': section,
          'subject': 'Science',
          'teacher_user_id': teacher,
          'weekly_periods': 4,
          'updated_by': principal,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('course_assignments', {
          'school_id': schoolId,
          'grade': '6',
          'section': section,
          'subject': 'English',
          'teacher_user_id': teacher,
          'weekly_periods': 3,
          'updated_by': principal,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('course_assignments', {
          'school_id': schoolId,
          'grade': '6',
          'section': section,
          'subject': 'Urdu',
          'teacher_user_id': teacher,
          'weekly_periods': 2,
          'updated_by': principal,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await txn.insert('course_assignments', {
        'school_id': schoolId,
        'grade': '7',
        'section': 'A',
        'subject': 'Mathematics',
        'teacher_user_id': teacher,
        'weekly_periods': 5,
        'updated_by': principal,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('course_assignments', {
        'school_id': schoolId,
        'grade': '7',
        'section': 'A',
        'subject': 'Science',
        'teacher_user_id': teacher,
        'weekly_periods': 4,
        'updated_by': principal,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('course_assignments', {
        'school_id': schoolId,
        'grade': '7',
        'section': 'A',
        'subject': 'English',
        'teacher_user_id': teacher,
        'weekly_periods': 3,
        'updated_by': principal,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      // --- Timetable entries for all classes (period 1 = Mathematics every day) ---
      final weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];
      for (final day in weekdays) {
        await txn.insert('timetable_entries', {
          'school_id': schoolId,
          'grade': '6',
          'section': 'A',
          'day': day,
          'period': 1,
          'start_minute': 480,
          'end_minute': 520,
          'subject': 'Mathematics',
          'teacher_user_id': teacher,
          'room': 'Room 6A',
          'created_by': teacher,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('timetable_entries', {
          'school_id': schoolId,
          'grade': '6',
          'section': 'B',
          'day': day,
          'period': 1,
          'start_minute': 480,
          'end_minute': 520,
          'subject': 'Mathematics',
          'teacher_user_id': teacher,
          'room': 'Room 6B',
          'created_by': teacher,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('timetable_entries', {
          'school_id': schoolId,
          'grade': '7',
          'section': 'A',
          'day': day,
          'period': 1,
          'start_minute': 480,
          'end_minute': 520,
          'subject': 'Mathematics',
          'teacher_user_id': teacher,
          'room': 'Room 7A',
          'created_by': teacher,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      // --- Additional attendance records for all students in 6-A ---
      for (var i = 1; i <= 5; i++) {
        final d = DateTime.now().subtract(Duration(days: i));
        final date =
            '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';
        // student1 is reserved by tests expecting a single record
        await txn.insert('attendance_entries', {
          'school_id': schoolId,
          'student_user_id': student2,
          'grade': '6',
          'section': 'A',
          'attendance_date': date,
          'subject': 'Mathematics',
          'status': i % 2 == 0 ? 'Absent' : 'Present',
          'marked_by_user_id': teacher,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await txn.insert('attendance_entries', {
          'school_id': schoolId,
          'student_user_id': student2,
          'grade': '6',
          'section': 'A',
          'attendance_date': date,
          'subject': 'Science',
          'status': 'Late',
          'marked_by_user_id': teacher,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }

      // --- Additional exam results ---
      await txn.insert('exam_results', {
        'school_id': schoolId,
        'student_user_id': student,
        'teacher_user_id': teacher,
        'grade': '6',
        'section': 'A',
        'subject': 'Science',
        'exam_type': 'Quiz',
        'exam_date': '2026-11-20',
        'marks_hundredths': 7800,
        'total_hundredths': 10000,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('exam_results', {
        'school_id': schoolId,
        'student_user_id': student2,
        'teacher_user_id': teacher,
        'grade': '6',
        'section': 'A',
        'subject': 'Science',
        'exam_type': 'Quiz',
        'exam_date': '2026-11-20',
        'marks_hundredths': 6500,
        'total_hundredths': 10000,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('exam_results', {
        'school_id': schoolId,
        'student_user_id': student,
        'teacher_user_id': teacher,
        'grade': '6',
        'section': 'A',
        'subject': 'Mathematics',
        'exam_type': 'Monthly Test',
        'exam_date': '2026-12-10',
        'marks_hundredths': 9200,
        'total_hundredths': 10000,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('exam_results', {
        'school_id': schoolId,
        'student_user_id': student2,
        'teacher_user_id': teacher,
        'grade': '6',
        'section': 'A',
        'subject': 'Mathematics',
        'exam_type': 'Monthly Test',
        'exam_date': '2026-12-10',
        'marks_hundredths': 7100,
        'total_hundredths': 10000,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      // --- Additional fee charges (December paid, January unpaid) ---
      final decChargeId = await txn.insert('fee_charges', {
        'school_id': schoolId,
        'student_user_id': student,
        'title': 'December tuition',
        'description': 'Monthly tuition fee',
        'amount_minor': 500000,
        'due_date': '2026-12-10',
        'created_by': finance,
      });
      await txn.insert('fee_payments', {
        'school_id': schoolId,
        'charge_id': decChargeId,
        'amount_minor': 500000,
        'payment_date': '2026-12-05',
        'method': 'Cash',
        'reference': 'DEC-RECEIPT',
        'received_by': finance,
      });

      await txn.insert('fee_charges', {
        'school_id': schoolId,
        'student_user_id': student,
        'title': 'January tuition',
        'description': 'Monthly tuition fee',
        'amount_minor': 500000,
        'due_date': '2027-01-10',
        'created_by': finance,
      });

      await txn.insert('fee_charges', {
        'school_id': schoolId,
        'student_user_id': student2,
        'title': 'December tuition',
        'description': 'Monthly tuition fee',
        'amount_minor': 500000,
        'due_date': '2026-12-10',
        'created_by': finance,
      });

      // --- Additional announcements ---
      await _insertRecord(
        txn,
        schoolId: schoolId,
        type: 'Announcements',
        title: 'Parent-Teacher Meeting',
        details: 'Scheduled for Saturday 10:00 AM in the school hall.',
        createdBy: principal,
        status: 'Published',
      );
      await _insertRecord(
        txn,
        schoolId: schoolId,
        type: 'Announcements',
        title: 'Winter Break',
        details: 'School will be closed from December 25 to January 5.',
        createdBy: principal,
        status: 'Published',
      );
      await _insertRecord(
        txn,
        schoolId: schoolId,
        type: 'Announcements',
        title: 'Science Fair',
        details: 'Grade 6 students to submit projects by December 15.',
        createdBy: teacher,
        status: 'Published',
      );
    }

    return ids;
  }

  Future<int> _insertUser(
    DatabaseExecutor db, {
    required int? schoolId,
    required String loginSchoolCode,
    required String username,
    required String name,
    required String role,
    String password = demoPassword,
  }) async {
    final salt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    final hash = await _hashPassword(password, salt);
    return db.insert('users', {
      'school_id': schoolId,
      'login_school_code': loginSchoolCode,
      'username': username,
      'full_name': name,
      'role': role,
      'password_salt': base64UrlEncode(salt),
      'password_hash': base64UrlEncode(hash),
    });
  }

  Future<void> _insertRecord(
    DatabaseExecutor db, {
    required int schoolId,
    required String type,
    required String title,
    required String details,
    required int createdBy,
    int? ownerUserId,
    String status = 'Open',
  }) async {
    await db.insert('school_records', {
      'school_id': schoolId,
      'record_type': type,
      'title': title,
      'details': details,
      'created_by': createdBy,
      'owner_user_id': ownerUserId,
      'status': status,
    });
  }

  Future<List<int>> _hashPassword(String password, List<int> salt) async {
    final secret = await _passwordKdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    return secret.extractBytes();
  }

  bool _constantTimeEquals(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    var difference = 0;
    for (var index = 0; index < first.length; index++) {
      difference |= first[index] ^ second[index];
    }
    return difference == 0;
  }

  Future<LocalUser?> authenticate({
    required String schoolCode,
    required String username,
    required String password,
  }) async {
    final normalizedCode = schoolCode.trim().toUpperCase();
    if (normalizedCode.isEmpty) {
      return null;
    }
    final normalizedUsername = username.trim();
    if (normalizedCode == platformAdminCode) {
      if (normalizedUsername != '1') return null;
      final platformRows = await _db.query(
        'platform_administrators',
        where: 'id = ? AND username = ? AND active = 1',
        whereArgs: [1, normalizedUsername],
      );
      if (platformRows.isEmpty) return null;
      final row = platformRows.first;
      final salt = base64Url.decode(row['password_salt']! as String);
      final expected = base64Url.decode(row['password_hash']! as String);
      final actual = await _hashPassword(password, salt);
      if (!_constantTimeEquals(expected, actual)) return null;
      return LocalUser(
        id: 1,
        schoolId: null,
        schoolCode: platformAdminCode,
        username: '1',
        name: row['full_name']! as String,
        role: 'Platform_Admin',
        schoolName: 'Platform Administration',
        platformAdministratorId: 1,
      );
    }

    final rows = await _db.rawQuery(
      '''
      SELECT u.*, COALESCE(u.school_id, s.id) AS resolved_school_id,
        COALESCE(s.name, 'School') AS school_name
      FROM users u
      JOIN schools s ON s.id = u.school_id OR
        (u.role = 'IT_Admin' AND s.code = u.login_school_code)
      WHERE u.login_school_code = ? AND u.username = ? AND u.active = 1
        AND s.active = 1
        AND (s.subscription_expires_on IS NULL OR
          s.subscription_expires_on >= date('now', 'localtime'))
      ''',
      [normalizedCode, normalizedUsername],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final salt = base64Url.decode(row['password_salt']! as String);
    final expected = base64Url.decode(row['password_hash']! as String);
    final actual = await _hashPassword(password, salt);
    if (!_constantTimeEquals(expected, actual)) return null;
    return _toUser(row);
  }

  Future<LocalUser?> userById(int id) async {
    final rows = await _db.rawQuery(
      '''
      SELECT u.*, COALESCE(u.school_id, s.id) AS resolved_school_id,
        COALESCE(s.name, 'School') AS school_name
      FROM users u JOIN schools s ON s.id = u.school_id OR
        (u.role = 'IT_Admin' AND s.code = u.login_school_code)
      WHERE u.id = ? AND u.active = 1
        AND s.active = 1
        AND (s.subscription_expires_on IS NULL OR
          s.subscription_expires_on >= date('now', 'localtime'))
      ''',
      [id],
    );
    return rows.isEmpty ? null : _toUser(rows.first);
  }

  LocalUser _toUser(Map<String, Object?> row) => LocalUser(
    id: row['id']! as int,
    schoolId: row['resolved_school_id'] as int? ?? row['school_id'] as int?,
    schoolCode: row['login_school_code']! as String,
    username: row['username']! as String,
    name: row['full_name']! as String,
    role: row['role']! as String,
    schoolName: row['school_name']! as String,
  );

  Future<void> changePassword(
    LocalUser user,
    String currentPassword,
    String newPassword,
  ) async {
    if (newPassword.length < 8) {
      throw ArgumentError('Use at least 8 characters for the new password.');
    }
    final table = user.isPlatformAdmin ? 'platform_administrators' : 'users';
    final accountId = user.isPlatformAdmin
        ? user.platformAdministratorId ?? user.id
        : user.id;
    final rows = await _db.query(
      table,
      columns: ['password_salt', 'password_hash'],
      where: 'id = ? AND active = 1',
      whereArgs: [accountId],
    );
    if (rows.isEmpty) throw StateError('This account is no longer active.');
    final row = rows.first;
    final salt = base64Url.decode(row['password_salt']! as String);
    final expected = base64Url.decode(row['password_hash']! as String);
    final actual = await _hashPassword(currentPassword, salt);
    if (!_constantTimeEquals(expected, actual)) {
      throw ArgumentError('The current password is incorrect.');
    }
    final newSalt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    final newHash = await _hashPassword(newPassword, newSalt);
    await _db.update(
      table,
      {
        'password_salt': base64UrlEncode(newSalt),
        'password_hash': base64UrlEncode(newHash),
      },
      where: 'id = ?',
      whereArgs: [accountId],
    );
  }

  Future<void> resetForgottenPassword({
    required String schoolCode,
    required String username,
    required String newPassword,
  }) async {
    if (schoolCode.trim().toUpperCase() != 'DEMO') {
      throw ArgumentError('Only the Demo school is available.');
    }
    if (newPassword.length < 8) {
      throw ArgumentError('Use at least 8 characters for the new password.');
    }
    final rows = await _db.query(
      'users',
      columns: ['id'],
      where: 'login_school_code = ? AND username = ? AND active = 1',
      whereArgs: ['DEMO', username.trim()],
      limit: 1,
    );
    if (rows.isEmpty) throw ArgumentError('SchoolSync ID was not found.');
    final salt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    final hash = await _hashPassword(newPassword, salt);
    await _db.update(
      'users',
      {
        'password_salt': base64UrlEncode(salt),
        'password_hash': base64UrlEncode(hash),
      },
      where: 'id = ?',
      whereArgs: [rows.first['id']],
    );
  }

  Future<int> createSchool(
    LocalUser actor, {
    required String name,
    required String code,
    required String adminUsername,
    required String adminName,
    required String adminPassword,
    required String subscriptionExpiresOn,
    String address = '',
  }) async {
    if (!actor.isPlatformAdmin) {
      throw StateError('Only the Platform Administrator can create schools.');
    }
    final normalizedName = name.trim();
    final normalizedCode = code.trim().toUpperCase();
    final normalizedAdminUsername = adminUsername.trim();
    final normalizedAdminName = adminName.trim();
    final normalizedExpiry = subscriptionExpiresOn.trim();
    if (normalizedName.isEmpty || normalizedAdminName.isEmpty) {
      throw ArgumentError('School and administrator names are required.');
    }
    if (!RegExp(r'^[A-Z0-9][A-Z0-9_-]{1,14}$').hasMatch(normalizedCode) ||
        normalizedCode == platformAdminCode) {
      throw ArgumentError(
        'Enter a unique 2-15 character school code using letters, numbers, - or _.',
      );
    }
    if (normalizedAdminUsername.isEmpty) {
      throw ArgumentError('Administrator SchoolSync ID is required.');
    }
    if (adminPassword.length < 8) {
      throw ArgumentError(
        'Administrator password must contain at least 8 characters.',
      );
    }
    final expiry = DateTime.tryParse(normalizedExpiry);
    if (expiry == null || _formatDemoDate(expiry) != normalizedExpiry) {
      throw ArgumentError('Enter a valid access-expiry date (YYYY-MM-DD).');
    }
    final today = DateTime.now();
    if (DateTime(
      expiry.year,
      expiry.month,
      expiry.day,
    ).isBefore(DateTime(today.year, today.month, today.day))) {
      throw ArgumentError('School access expiry cannot be in the past.');
    }

    return _db.transaction((txn) async {
      final duplicateCode = await txn.query(
        'schools',
        columns: ['id'],
        where: 'code = ?',
        whereArgs: [normalizedCode],
        limit: 1,
      );
      if (duplicateCode.isNotEmpty) {
        throw ArgumentError('That school code is already in use.');
      }
      final schoolId = await txn.insert('schools', {
        'code': normalizedCode,
        'name': normalizedName,
        'address': address.trim(),
        'subscription_expires_on': normalizedExpiry,
      });
      await _insertUser(
        txn,
        schoolId: null,
        loginSchoolCode: normalizedCode,
        username: normalizedAdminUsername,
        name: normalizedAdminName,
        role: 'IT_Admin',
        password: adminPassword,
      );
      await txn.insert('activity_log', {
        'school_id': schoolId,
        'action': 'School created',
        'entity_type': 'school',
        'entity_id': schoolId,
        'details':
            'Platform Administrator ${actor.username} created $normalizedName ($normalizedCode).',
      });
      return schoolId;
    });
  }

  Future<void> updateSchool(
    LocalUser actor, {
    required int schoolId,
    required String name,
    required String code,
    required String address,
  }) async {
    if (!actor.isPlatformAdmin && actor.role != 'IT_Admin') {
      throw StateError('Only an administrator can edit schools.');
    }
    if (name.trim().isEmpty) {
      throw ArgumentError('School name is required.');
    }
    final normalizedCode = code.trim().toUpperCase();
    if (normalizedCode.isEmpty) {
      throw ArgumentError('School code is required.');
    }
    await _db.transaction((txn) async {
      final school = await txn.query(
        'schools',
        columns: ['code'],
        where: 'id = ?',
        whereArgs: [schoolId],
        limit: 1,
      );
      if (school.isEmpty) throw StateError('School was not found.');
      final currentCode = school.first['code']! as String;
      if (!actor.isPlatformAdmin &&
          (actor.schoolId != schoolId || normalizedCode != currentCode)) {
        throw StateError(
          'A school administrator may edit only their school name and address.',
        );
      }
      if (currentCode == 'DEMO' && normalizedCode != 'DEMO') {
        throw StateError('The built-in Demo school code cannot be changed.');
      }
      final duplicateCode = await txn.query(
        'schools',
        columns: ['id'],
        where: 'code = ? AND id != ?',
        whereArgs: [normalizedCode, schoolId],
        limit: 1,
      );
      if (duplicateCode.isNotEmpty) {
        throw ArgumentError('That school code is already in use.');
      }
      final changed = await txn.update(
        'schools',
        {
          'name': name.trim(),
          'code': normalizedCode,
          'address': address.trim(),
        },
        where: 'id = ?',
        whereArgs: [schoolId],
      );
      if (changed != 1) throw StateError('School was not found.');
      if (normalizedCode != currentCode) {
        await txn.update(
          'users',
          {'login_school_code': normalizedCode},
          where: '''
            school_id = ? OR (role = 'IT_Admin' AND login_school_code = ?)
          ''',
          whereArgs: [schoolId, currentCode],
        );
      }
    });
  }

  Future<void> setSchoolActive(
    LocalUser actor, {
    required int schoolId,
    required bool active,
  }) async {
    if (!actor.isPlatformAdmin) {
      throw StateError(
        'Only the platform administrator can change school access.',
      );
    }
    final school = await _db.query(
      'schools',
      columns: ['code', 'active'],
      where: 'id = ?',
      whereArgs: [schoolId],
      limit: 1,
    );
    if (school.isEmpty) throw StateError('School was not found.');
    if (school.first['code'] == 'DEMO' && !active) {
      throw StateError('The Demo school must remain active.');
    }
    final changed = await _db.update(
      'schools',
      {'active': active ? 1 : 0},
      where: 'id = ?',
      whereArgs: [schoolId],
    );
    if (changed != 1) throw StateError('School was not found.');
    await _db.insert('activity_log', {
      'school_id': schoolId,
      'action': active ? 'School activated' : 'School deactivated',
      'entity_type': 'school',
      'entity_id': schoolId,
      'details':
          'Platform Administrator ${actor.username} updated school access.',
    });
  }

  Future<List<Map<String, Object?>>> schoolsFor(LocalUser actor) async {
    if (actor.isPlatformAdmin) {
      return schoolOverviewFor(actor);
    }
    if (actor.schoolId == null) return [];
    return _db.rawQuery(
      '''
      SELECT s.*,
        CASE WHEN s.subscription_expires_on IS NOT NULL AND
          s.subscription_expires_on < date('now', 'localtime')
          THEN 'Expired' ELSE 'Active' END AS status
      FROM schools s
      WHERE s.id = ? AND s.active = 1
        AND (s.subscription_expires_on IS NULL OR
          s.subscription_expires_on >= date('now', 'localtime'))
      ORDER BY s.name
      ''',
      [actor.schoolId],
    );
  }

  Future<List<Map<String, Object?>>> schoolOverviewFor(LocalUser actor) async {
    if (!actor.isPlatformAdmin && actor.schoolId == null) return [];
    final schoolFilter = actor.isPlatformAdmin ? '' : 'WHERE s.id = ?';
    final args = actor.isPlatformAdmin
        ? <Object?>[]
        : <Object?>[actor.schoolId];
    return _db.rawQuery('''
      SELECT s.*,
        CASE WHEN s.active = 0 THEN 'Inactive'
          WHEN s.subscription_expires_on IS NOT NULL AND
            s.subscription_expires_on < date('now', 'localtime')
            THEN 'Expired'
          ELSE 'Active' END AS status,
        (SELECT COUNT(*) FROM users u WHERE u.active = 1 AND
          (u.school_id = s.id OR
           (u.role = 'IT_Admin' AND u.login_school_code = s.code))) AS account_count,
        (SELECT COUNT(*) FROM users u WHERE u.active = 1 AND
          u.school_id = s.id AND u.role = 'Student') AS student_count,
        (SELECT COUNT(*) FROM users u WHERE u.active = 1 AND
          u.school_id = s.id AND u.role = 'Teacher') AS teacher_count
      FROM schools s $schoolFilter ORDER BY s.name
    ''', args);
  }

  Future<String> extendSchoolAccess(
    LocalUser actor, {
    required int schoolId,
    required int extensionDays,
  }) async {
    if (!actor.isPlatformAdmin) {
      throw StateError(
        'Only the Platform Administrator can extend school access.',
      );
    }
    if (extensionDays < 1 || extensionDays > 3650) {
      throw ArgumentError('Choose an extension between 1 and 3650 days.');
    }
    final schools = await _db.query(
      'schools',
      columns: ['code', 'subscription_expires_on'],
      where: 'id = ?',
      whereArgs: [schoolId],
      limit: 1,
    );
    if (schools.isEmpty) throw StateError('School was not found.');
    final today = DateTime.now();
    final currentExpiry = DateTime.tryParse(
      schools.first['subscription_expires_on'] as String? ?? '',
    );
    final start =
        currentExpiry != null &&
            !DateTime(
              currentExpiry.year,
              currentExpiry.month,
              currentExpiry.day,
            ).isBefore(DateTime(today.year, today.month, today.day))
        ? currentExpiry
        : today;
    final newExpiry = _formatDemoDate(start.add(Duration(days: extensionDays)));
    final changed = await _db.update(
      'schools',
      {'subscription_expires_on': newExpiry},
      where: 'id = ?',
      whereArgs: [schoolId],
    );
    if (changed != 1) throw StateError('School access could not be extended.');
    await _db.insert('activity_log', {
      'school_id': schoolId,
      'action': 'School access extended',
      'entity_type': 'school',
      'entity_id': schoolId,
      'details':
          'Platform Administrator ${actor.username} extended access by $extensionDays days through $newExpiry.',
    });
    return newExpiry;
  }

  Future<List<Map<String, Object?>>> usersFor(
    LocalUser actor, {
    int? schoolId,
    String? role,
  }) async {
    if (actor.isPlatformAdmin) {
      if (schoolId == null) {
        return _accountRows(
          await _db.query('users', orderBy: 'role, full_name'),
        );
      }
      final schools = await _db.query(
        'schools',
        columns: ['code'],
        where: 'id = ?',
        whereArgs: [schoolId],
      );
      if (schools.isEmpty) return [];
      final schoolCode = schools.first['code']! as String;
      final args = <Object?>[schoolId, 'IT_Admin', schoolCode];
      final roleFilter = role == null ? '' : ' AND role = ?';
      if (role != null) args.add(role);
      return _accountRows(
        await _db.rawQuery(
          'SELECT * FROM users WHERE '
          '(school_id = ? OR (role = ? AND login_school_code = ?))'
          '$roleFilter ORDER BY role, full_name',
          args,
        ),
      );
    }
    if (actor.schoolId == null) return [];
    final schoolCode = await _schoolCodeForId(actor.schoolId!);
    final where = StringBuffer(
      "(school_id = ? OR (role = 'IT_Admin' AND login_school_code = ?))",
    );
    final args = <Object?>[actor.schoolId, schoolCode];
    if (role != null) {
      where.write(' AND role = ?');
      args.add(role);
    }
    return _accountRows(
      await _db.query(
        'users',
        where: where.toString(),
        whereArgs: args,
        orderBy: 'role, full_name',
      ),
    );
  }

  List<Map<String, Object?>> _accountRows(List<Map<String, Object?>> rows) =>
      rows
          .map(
            (row) => {
              ...row,
              'user_type': row['role'],
              'is_active': (row['active'] as num? ?? 0) != 0,
            },
          )
          .toList();

  Future<void> updateAccount(
    LocalUser actor, {
    required int userId,
    required String name,
    String? newPassword,
  }) async {
    await _managedAccount(actor, userId);
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw ArgumentError('Full name is required.');
    }
    final values = <String, Object?>{'full_name': normalizedName};
    if (newPassword != null && newPassword.isNotEmpty) {
      if (newPassword.length < 8) {
        throw ArgumentError('Password must contain at least 8 characters.');
      }
      final salt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
      final hash = await _hashPassword(newPassword, salt);
      values['password_salt'] = base64UrlEncode(salt);
      values['password_hash'] = base64UrlEncode(hash);
    }
    final changed = await _db.update(
      'users',
      values,
      where: 'id = ?',
      whereArgs: [userId],
    );
    if (changed != 1) throw StateError('Account could not be updated.');
  }

  Future<Map<String, Object?>> _managedAccount(
    LocalUser actor,
    int userId,
  ) async {
    if (!actor.isPlatformAdmin && actor.role != 'IT_Admin') {
      throw StateError(
        'Only a school or platform administrator can manage accounts.',
      );
    }
    if (actor.isPlatformAdmin) {
      final rows = await _db.rawQuery(
        '''
        SELECT u.id, u.school_id, u.role, u.login_school_code
        FROM users u JOIN schools s ON s.id = u.school_id OR
          (u.role = 'IT_Admin' AND s.code = u.login_school_code)
        WHERE u.id = ?
        ''',
        [userId],
      );
      if (rows.isEmpty) throw StateError('School account was not found.');
      return rows.first;
    }
    final schoolId = actor.schoolId;
    if (schoolId == null) throw StateError('Your account has no school.');
    final schoolCode = await _schoolCodeForId(schoolId);
    final rows = await _db.rawQuery(
      '''
      SELECT id, school_id, role, login_school_code FROM users
      WHERE id = ? AND
        (school_id = ? OR (role = 'IT_Admin' AND login_school_code = ?))
      ''',
      [userId, schoolId, schoolCode],
    );
    if (rows.isEmpty) throw StateError('Account is outside your school.');
    return rows.first;
  }

  Future<void> setAccountActive(
    LocalUser actor, {
    required int userId,
    required bool active,
  }) async {
    await _managedAccount(actor, userId);
    if (!actor.isPlatformAdmin && actor.id == userId && !active) {
      throw StateError('You cannot deactivate the account you are using.');
    }
    final changed = await _db.update(
      'users',
      {'active': active ? 1 : 0},
      where: 'id = ?',
      whereArgs: [userId],
    );
    if (changed != 1) throw StateError('Account could not be updated.');
  }

  Future<void> resetAccountPassword(
    LocalUser actor, {
    required int userId,
    required String newPassword,
  }) async {
    await _managedAccount(actor, userId);
    if (newPassword.length < 8) {
      throw ArgumentError('Password must contain at least 8 characters.');
    }
    final salt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    final hash = await _hashPassword(newPassword, salt);
    final changed = await _db.update(
      'users',
      {
        'password_salt': base64UrlEncode(salt),
        'password_hash': base64UrlEncode(hash),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    if (changed != 1) throw StateError('Account could not be updated.');
  }

  Future<void> createAccount(
    LocalUser actor, {
    required String username,
    required String name,
    required String role,
    required String password,
    String? schoolCode,
    String grade = '',
    String section = '',
    String rollNumber = '',
    String subjects = '',
    String assignedGrades = '',
  }) async {
    if (!_roles.contains(role)) throw ArgumentError('Choose a valid role.');
    if (username.trim().isEmpty || name.trim().isEmpty) {
      throw ArgumentError('SchoolSync ID and full name are required.');
    }
    if (password.length < 8) {
      throw ArgumentError('Password must contain at least 8 characters.');
    }

    int schoolId;
    late final String loginSchoolCode;
    if (actor.isPlatformAdmin) {
      final selectedCode = schoolCode?.trim().toUpperCase() ?? '';
      if (selectedCode.isEmpty) {
        throw ArgumentError('Select a school for this account.');
      }
      final rows = await _db.query(
        'schools',
        columns: ['id'],
        where: '''
          code = ? AND active = 1 AND
          (subscription_expires_on IS NULL OR
            subscription_expires_on >= date('now', 'localtime'))
        ''',
        whereArgs: [selectedCode],
      );
      if (rows.isEmpty) {
        throw ArgumentError('That school does not exist or is inactive.');
      }
      schoolId = rows.first['id']! as int;
      loginSchoolCode = selectedCode;
    } else {
      if (actor.role != 'IT_Admin' &&
          !(actor.role == 'GR_Office' && role == 'Student')) {
        throw StateError('Your role cannot create this account.');
      }
      final actorSchoolId = actor.schoolId;
      if (actorSchoolId == null) {
        throw StateError('Your account has no school.');
      }
      schoolId = actorSchoolId;
      loginSchoolCode = await _schoolCodeForId(schoolId);
      if (actor.role == 'IT_Admin' && role == 'IT_Admin') {
        throw StateError(
          'Only the platform administrator can create a school administrator.',
        );
      }
    }

    await _db.transaction((txn) async {
      final userId = await _insertUser(
        txn,
        schoolId: role == 'IT_Admin' ? null : schoolId,
        loginSchoolCode: loginSchoolCode,
        username: username.trim(),
        name: name.trim(),
        role: role,
        password: password,
      );
      if (role == 'Student') {
        await txn.insert('student_profiles', {
          'user_id': userId,
          'school_id': schoolId,
          'grade': grade.trim(),
          'section': section.trim(),
          'roll_number': rollNumber.trim(),
        });
      } else if (role == 'Teacher') {
        await txn.insert('teacher_profiles', {
          'user_id': userId,
          'school_id': schoolId,
          'subjects': subjects.trim(),
          'assigned_grades': assignedGrades.trim(),
        });
      }
    });
  }

  Future<Map<String, Object?>?> admissionStatusLookup({
    required String reference,
    required String guardianPhone,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT application_ref, applicant_name, applied_grade, applied_section,
        status, review_note, created_at
      FROM admission_applications
      WHERE application_ref = ? AND guardian_phone = ?
      LIMIT 1
      ''',
      [reference.trim().toUpperCase(), guardianPhone.trim()],
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<bool> admissionIntakeOpenFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    if (!const {'IT_Admin', 'GR_Office', 'Principal'}.contains(viewer.role)) {
      throw StateError('Your role cannot view admission intake settings.');
    }
    final rows = await _db.query(
      'admission_intake',
      columns: ['is_open'],
      where: 'school_id = ?',
      whereArgs: [schoolId],
      limit: 1,
    );
    return rows.isNotEmpty && rows.first['is_open'] == 1;
  }

  Future<void> setAdmissionIntakeOpen(
    LocalUser actor, {
    required bool isOpen,
  }) async {
    if (actor.role != 'IT_Admin') {
      throw StateError('Only an IT Admin can change admission intake.');
    }
    final schoolId = _requireSchool(actor);
    await _db.insert('admission_intake', {
      'school_id': schoolId,
      'is_open': isOpen ? 1 : 0,
      'updated_by': actor.id,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _logActivity(
      actor,
      isOpen ? 'Opened admission intake' : 'Closed admission intake',
      entityType: 'admission_intake',
      entityId: schoolId,
    );
  }

  Future<List<Map<String, Object?>>> admissionsFor(
    LocalUser actor, {
    String? status,
  }) async {
    if (!const {'IT_Admin', 'GR_Office', 'Principal'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Your role cannot view admission applications.');
    }
    const statuses = {
      'Pending Review',
      'Corrections Requested',
      'Approved',
      'Rejected',
      'Enrolled',
    };
    if (status != null && !statuses.contains(status)) {
      throw ArgumentError('Choose a valid admission status.');
    }
    final filters = <String>['a.school_id = ?'];
    final args = <Object?>[actor.schoolId];
    if (status != null) {
      filters.add('a.status = ?');
      args.add(status);
    }
    return _db.rawQuery('''
      SELECT a.*, u.username AS student_username
      FROM admission_applications a
      LEFT JOIN users u ON u.id = a.student_user_id
      WHERE ${filters.join(' AND ')}
      ORDER BY a.id DESC
      LIMIT 200
      ''', args);
  }

  void _validateAdmissionDetails({
    required String applicantName,
    required String guardianName,
    required String appliedGrade,
    required String appliedSection,
    required String dateOfBirth,
    required String gender,
    required String guardianPhone,
    required String address,
  }) {
    if (applicantName.trim().isEmpty ||
        guardianName.trim().isEmpty ||
        appliedGrade.trim().isEmpty ||
        appliedSection.trim().isEmpty) {
      throw ArgumentError(
        'Student name, guardian, grade, and section are required.',
      );
    }
    if (applicantName.trim().length > 160 ||
        guardianName.trim().length > 160 ||
        appliedGrade.trim().length > 80 ||
        appliedSection.trim().length > 80 ||
        guardianPhone.trim().length > 40 ||
        address.trim().length > 1000) {
      throw ArgumentError('An admission field exceeds its allowed length.');
    }
    final normalizedDate = dateOfBirth.trim();
    if (normalizedDate.isNotEmpty && !_isValidIsoDate(normalizedDate)) {
      throw ArgumentError('Date of birth must use YYYY-MM-DD format.');
    }
    if (!const {'', 'Female', 'Male', 'Other'}.contains(gender.trim())) {
      throw ArgumentError('Choose a valid gender.');
    }
  }

  bool _isValidIsoDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse(value);
    return parsed != null && parsed.toIso8601String().substring(0, 10) == value;
  }

  Future<int> createAdmission(
    LocalUser actor, {
    required String applicantName,
    required String guardianName,
    required String appliedGrade,
    required String appliedSection,
    String guardianPhone = '',
    String dateOfBirth = '',
    String gender = '',
    String address = '',
  }) async {
    if (!const {'IT_Admin', 'GR_Office', 'Principal'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Your role cannot submit admission applications.');
    }
    _validateAdmissionDetails(
      applicantName: applicantName,
      guardianName: guardianName,
      appliedGrade: appliedGrade,
      appliedSection: appliedSection,
      dateOfBirth: dateOfBirth,
      gender: gender,
      guardianPhone: guardianPhone,
      address: address,
    );
    if (!await admissionIntakeOpenFor(actor)) {
      throw StateError('Admission intake is closed.');
    }
    final schoolCode = await _schoolCodeForId(actor.schoolId!);
    return _db.transaction((txn) async {
      final id = await txn.insert('admission_applications', {
        'school_id': actor.schoolId,
        'application_ref': '',
        'applicant_name': applicantName.trim(),
        'guardian_name': guardianName.trim(),
        'guardian_phone': guardianPhone.trim(),
        'applied_grade': appliedGrade.trim(),
        'applied_section': appliedSection.trim(),
        'date_of_birth': dateOfBirth.trim(),
        'gender': gender.trim(),
        'address': address.trim(),
        'created_by': actor.id,
      });
      await txn.update(
        'admission_applications',
        {'application_ref': '$schoolCode-AD-${id.toString().padLeft(5, '0')}'},
        where: 'id = ? AND school_id = ?',
        whereArgs: [id, actor.schoolId],
      );
      return id;
    });
  }

  Future<void> reviseAdmission(
    LocalUser actor, {
    required int applicationId,
    required String applicantName,
    required String guardianName,
    required String appliedGrade,
    required String appliedSection,
    String guardianPhone = '',
    String dateOfBirth = '',
    String gender = '',
    String address = '',
  }) async {
    if (actor.role != 'GR_Office' || actor.schoolId == null) {
      throw StateError('Only the GR Office can revise an application.');
    }
    _validateAdmissionDetails(
      applicantName: applicantName,
      guardianName: guardianName,
      appliedGrade: appliedGrade,
      appliedSection: appliedSection,
      dateOfBirth: dateOfBirth,
      gender: gender,
      guardianPhone: guardianPhone,
      address: address,
    );
    final changed = await _db.update(
      'admission_applications',
      {
        'applicant_name': applicantName.trim(),
        'guardian_name': guardianName.trim(),
        'guardian_phone': guardianPhone.trim(),
        'applied_grade': appliedGrade.trim(),
        'applied_section': appliedSection.trim(),
        'date_of_birth': dateOfBirth.trim(),
        'gender': gender.trim(),
        'address': address.trim(),
        'status': 'Pending Review',
        'review_note': '',
      },
      where: '''
        id = ? AND school_id = ? AND status = 'Corrections Requested'
      ''',
      whereArgs: [applicationId, actor.schoolId],
    );
    if (changed != 1) {
      throw StateError(
        'This application is no longer waiting for corrections.',
      );
    }
  }

  Future<void> reviewAdmission(
    LocalUser actor, {
    required int applicationId,
    required String status,
    String note = '',
  }) async {
    if (!const {'IT_Admin', 'GR_Office', 'Principal'}.contains(actor.role) ||
        actor.schoolId == null ||
        !const {
          'Approved',
          'Rejected',
          'Corrections Requested',
        }.contains(status)) {
      throw StateError('Your role cannot review this admission application.');
    }
    if (status != 'Approved' && note.trim().isEmpty) {
      throw ArgumentError('Add a reason for this admission decision.');
    }
    if (actor.role == 'GR_Office' && status != 'Corrections Requested') {
      throw StateError('The GR Office can only request corrections.');
    }
    final changed = await _db.update(
      'admission_applications',
      {'status': status, 'review_note': note.trim()},
      where: '''
        id = ? AND school_id = ? AND student_user_id IS NULL
          AND status IN ('Pending Review', 'Corrections Requested')
      ''',
      whereArgs: [applicationId, actor.schoolId],
    );
    if (changed != 1) {
      throw StateError(
        'This application is not available for review in your school.',
      );
    }
  }

  Future<int> enrollAdmission(
    LocalUser actor, {
    required int applicationId,
    required String username,
    required String password,
    required String rollNumber,
  }) async {
    if (!const {'IT_Admin', 'GR_Office', 'Principal'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError(
        'Only the administrator or GR Office can enroll students.',
      );
    }
    final normalizedUsername = username.trim();
    final normalizedRollNumber = rollNumber.trim();
    if (normalizedUsername.isEmpty || normalizedRollNumber.isEmpty) {
      throw ArgumentError('SchoolSync ID and roll number are required.');
    }
    if (password.length < 8) {
      throw ArgumentError('Password must contain at least 8 characters.');
    }
    final schoolCode = await _schoolCodeForId(actor.schoolId!);
    return _db.transaction((txn) async {
      final applications = await txn.query(
        'admission_applications',
        where: '''
          id = ? AND school_id = ? AND status = 'Approved'
            AND student_user_id IS NULL
        ''',
        whereArgs: [applicationId, actor.schoolId],
      );
      if (applications.isEmpty) {
        throw StateError('Approve this application before enrolling.');
      }
      final application = applications.first;
      final duplicateRoll = await txn.query(
        'student_profiles',
        columns: ['user_id'],
        where: '''
          school_id = ? AND grade = ? AND section = ? AND roll_number = ?
        ''',
        whereArgs: [
          actor.schoolId,
          application['applied_grade'],
          application['applied_section'],
          normalizedRollNumber,
        ],
        limit: 1,
      );
      if (duplicateRoll.isNotEmpty) {
        throw ArgumentError('That roll number is already used in this class.');
      }
      final userId = await _insertUser(
        txn,
        schoolId: actor.schoolId,
        loginSchoolCode: schoolCode,
        username: normalizedUsername,
        name: application['applicant_name']! as String,
        role: 'Student',
        password: password,
      );
      await txn.insert('student_profiles', {
        'user_id': userId,
        'school_id': actor.schoolId,
        'grade': application['applied_grade'],
        'section': application['applied_section'],
        'roll_number': normalizedRollNumber,
        'guardian_name': application['guardian_name'],
        'guardian_phone': application['guardian_phone'],
      });
      final changed = await txn.update(
        'admission_applications',
        {'status': 'Enrolled', 'student_user_id': userId},
        where: '''
          id = ? AND school_id = ? AND status = 'Approved'
            AND student_user_id IS NULL
        ''',
        whereArgs: [applicationId, actor.schoolId],
      );
      if (changed != 1) {
        throw StateError('This application was already enrolled.');
      }
      return userId;
    });
  }

  Future<Map<String, Object?>> timetableSettingsFor(LocalUser actor) async {
    if (actor.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'FA',
          'Teacher',
          'Student',
        }.contains(actor.role)) {
      throw StateError('Your role cannot view the school timetable.');
    }
    final rows = await _db.query(
      'timetable_settings',
      where: 'school_id = ?',
      whereArgs: [actor.schoolId],
    );
    final row = rows.isEmpty
        ? <String, Object?>{
            'school_start_minute': 480,
            'period_duration_minutes': 40,
            'period_count': 6,
            'break_name': 'Break',
            'break_after_period': 4,
            'break_duration_minutes': 20,
            'school_days': jsonEncode(_schoolDays.take(5).toList()),
          }
        : Map<String, Object?>.from(rows.first);
    final decodedDays = jsonDecode(row['school_days']! as String);
    if (decodedDays is! List ||
        decodedDays.any(
          (day) => day is! String || !_schoolDays.contains(day),
        )) {
      throw StateError('The saved school-day schedule is invalid.');
    }
    final days = List<String>.from(decodedDays);
    final configured = rows.isNotEmpty;
    return {
      ...row,
      'configured': configured,
      'school_days': days,
      'periods': _calculatePeriods(row),
    };
  }

  List<Map<String, int>> _calculatePeriods(Map<String, Object?> settings) {
    final start = settings['school_start_minute']! as int;
    final duration = settings['period_duration_minutes']! as int;
    final count = settings['period_count']! as int;
    final breakAfter = settings['break_after_period'] as int?;
    final breakDuration = settings['break_duration_minutes']! as int;
    var cursor = start;
    final periods = <Map<String, int>>[];
    for (var period = 1; period <= count; period++) {
      final end = cursor + duration;
      periods.add({'period': period, 'start': cursor, 'end': end});
      cursor = end;
      if (period == breakAfter) cursor += breakDuration;
    }
    return periods;
  }

  Future<void> saveTimetableSettings(
    LocalUser actor, {
    required int startMinute,
    required int periodDurationMinutes,
    required int periodCount,
    required List<String> schoolDays,
    String breakName = 'Break',
    int? breakAfterPeriod,
    int breakDurationMinutes = 0,
  }) async {
    if (!const {'FA', 'Principal', 'IT_Admin'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only the Faculty Advisor can configure the timetable.');
    }
    if (startMinute < 0 ||
        startMinute > 1439 ||
        periodDurationMinutes < 5 ||
        periodDurationMinutes > 180 ||
        periodCount < 1 ||
        periodCount > 8) {
      throw ArgumentError(
        'The school period settings are outside valid limits.',
      );
    }
    final days = schoolDays.toSet();
    if (days.isEmpty ||
        days.length != schoolDays.length ||
        !days.every(_schoolDays.contains)) {
      throw ArgumentError('Select at least one valid school day.');
    }
    if (breakAfterPeriod != null &&
        (breakAfterPeriod < 1 || breakAfterPeriod >= periodCount)) {
      throw ArgumentError('Place the break between two teaching periods.');
    }
    if ((breakAfterPeriod == null && breakDurationMinutes != 0) ||
        (breakAfterPeriod != null &&
            (breakDurationMinutes < 5 || breakDurationMinutes > 180))) {
      throw ArgumentError('Enter a valid break duration.');
    }
    if (breakName.trim().length > 50) {
      throw ArgumentError('Break name must be 50 characters or fewer.');
    }
    final totalMinutes =
        startMinute +
        periodCount * periodDurationMinutes +
        (breakAfterPeriod == null ? 0 : breakDurationMinutes);
    if (totalMinutes > 1440) {
      throw ArgumentError('The configured school day ends after midnight.');
    }
    await _db.insert('timetable_settings', {
      'school_id': actor.schoolId,
      'school_start_minute': startMinute,
      'period_duration_minutes': periodDurationMinutes,
      'period_count': periodCount,
      'break_name': breakName.trim().isEmpty ? 'Break' : breakName.trim(),
      'break_after_period': breakAfterPeriod,
      'break_duration_minutes': breakDurationMinutes,
      'school_days': jsonEncode(_schoolDays.where(days.contains).toList()),
      'updated_by': actor.id,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> timetableFor(LocalUser actor) async {
    if (actor.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'FA',
          'Teacher',
          'Student',
        }.contains(actor.role)) {
      throw StateError('Your role cannot view the school timetable.');
    }
    return _db.rawQuery(
      '''
      SELECT t.*, u.full_name AS teacher_name
      FROM timetable_entries t
      JOIN users u ON u.id = t.teacher_user_id
      WHERE t.school_id = ?
        AND (? != 'Student' OR EXISTS (
          SELECT 1 FROM student_profiles p
          WHERE p.user_id = ? AND p.school_id = t.school_id
            AND p.grade = t.grade AND p.section = t.section
        ))
        AND (? != 'Teacher' OR t.teacher_user_id = ?)
      ORDER BY CASE t.day
        WHEN 'Monday' THEN 1 WHEN 'Tuesday' THEN 2 WHEN 'Wednesday' THEN 3
        WHEN 'Thursday' THEN 4 WHEN 'Friday' THEN 5 WHEN 'Saturday' THEN 6
        ELSE 7 END, t.period, t.grade, t.section
      ''',
      [actor.schoolId, actor.role, actor.id, actor.role, actor.id],
    );
  }

  Future<void> addTimetableEntry(
    LocalUser actor, {
    required String grade,
    required String section,
    required String day,
    required int period,
    required String subject,
    required int teacherId,
    String room = '',
  }) async {
    if (!const {'FA', 'Principal', 'IT_Admin'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only the Faculty Advisor can add timetable lessons.');
    }
    final normalizedGrade = grade.trim();
    final normalizedSection = section.trim();
    final normalizedSubject = subject.trim();
    if (normalizedGrade.isEmpty ||
        normalizedSection.isEmpty ||
        normalizedSubject.isEmpty ||
        normalizedSubject.length > 120 ||
        room.trim().length > 80) {
      throw ArgumentError('Enter a class, subject, and valid room.');
    }
    if (!_schoolDays.contains(day)) {
      throw ArgumentError('Choose a valid school day.');
    }
    final settings = await timetableSettingsFor(actor);
    final days = settings['school_days']! as List<String>;
    final periods = settings['periods']! as List<Map<String, int>>;
    if (!days.contains(day) || period < 1 || period > periods.length) {
      throw ArgumentError('Choose an active day and teaching period.');
    }
    final teacherRows = await _db.query(
      'users',
      columns: ['id'],
      where: 'id = ? AND school_id = ? AND role = ? AND active = 1',
      whereArgs: [teacherId, actor.schoolId, 'Teacher'],
    );
    if (teacherRows.isEmpty) {
      throw StateError('Choose an active teacher from your school.');
    }
    final teacher = LocalUser(
      id: teacherId,
      schoolId: actor.schoolId,
      schoolCode: actor.schoolCode,
      username: '',
      name: '',
      role: 'Teacher',
      schoolName: actor.schoolName,
    );
    if (!await _teacherAssignedToClass(
      teacher,
      normalizedGrade,
      normalizedSection,
    )) {
      throw StateError('Assign the teacher to this class before scheduling.');
    }
    final courseRows = await _db.query(
      'course_assignments',
      columns: ['id'],
      where: '''
        school_id = ? AND grade = ? AND section = ? AND subject = ?
          AND teacher_user_id = ?
      ''',
      whereArgs: [
        actor.schoolId,
        normalizedGrade,
        normalizedSection,
        normalizedSubject,
        teacherId,
      ],
      limit: 1,
    );
    if (courseRows.isEmpty) {
      throw StateError(
        'Assign this teacher to the subject and class before scheduling.',
      );
    }
    final clash = await _db.rawQuery(
      '''
      SELECT grade, section, teacher_user_id
      FROM timetable_entries
      WHERE school_id = ? AND day = ? AND period = ?
        AND ((grade = ? AND section = ?) OR teacher_user_id = ?)
      LIMIT 1
      ''',
      [
        actor.schoolId,
        day,
        period,
        normalizedGrade,
        normalizedSection,
        teacherId,
      ],
    );
    if (clash.isNotEmpty) {
      final existing = clash.first;
      if (existing['grade'] == normalizedGrade &&
          existing['section'] == normalizedSection) {
        throw StateError('This class already has a lesson in that period.');
      }
      throw StateError('This teacher is already scheduled in that period.');
    }
    final time = periods[period - 1];
    await _db.insert('timetable_entries', {
      'school_id': actor.schoolId,
      'grade': normalizedGrade,
      'section': normalizedSection,
      'day': day,
      'period': period,
      'start_minute': time['start'],
      'end_minute': time['end'],
      'subject': normalizedSubject,
      'teacher_user_id': teacherId,
      'room': room.trim(),
      'created_by': actor.id,
    });
  }

  Future<void> deleteTimetableEntry(LocalUser actor, int entryId) async {
    if (!const {'FA', 'Principal', 'IT_Admin'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only the Faculty Advisor can edit timetable lessons.');
    }
    final deleted = await _db.delete(
      'timetable_entries',
      where: 'id = ? AND school_id = ?',
      whereArgs: [entryId, actor.schoolId],
    );
    if (deleted != 1) throw StateError('The timetable lesson was not found.');
  }

  Future<List<Map<String, Object?>>> feesFor(LocalUser actor) async {
    if (actor.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'Finance',
          'Student',
        }.contains(actor.role)) {
      throw StateError('Your role cannot view fee records.');
    }
    final studentFilter = actor.role == 'Student'
        ? 'AND c.student_user_id = ?'
        : '';
    final args = <Object?>[actor.schoolId];
    if (actor.role == 'Student') args.add(actor.id);
    args.add(_today());
    return _db.rawQuery('''
      WITH charges AS (
        SELECT c.*, u.full_name AS student_name,
          u.username AS student_username,
          COALESCE((
            SELECT SUM(p.amount_minor) FROM fee_payments p
            WHERE p.charge_id = c.id AND p.school_id = c.school_id
          ), 0) AS paid_minor
        FROM fee_charges c
        JOIN users u ON u.id = c.student_user_id
        WHERE c.school_id = ? $studentFilter
      )
      SELECT charges.*,
        CASE WHEN amount_minor > paid_minor
          THEN amount_minor - paid_minor ELSE 0 END AS balance_minor,
        CASE WHEN paid_minor >= amount_minor THEN 'Paid'
          WHEN due_date < ? THEN 'Overdue'
          ELSE 'Unpaid' END AS status
      FROM charges
      ORDER BY due_date, id
      ''', args);
  }

  Future<List<Map<String, Object?>>> feePaymentsFor(LocalUser actor) async {
    if (actor.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'Finance',
          'Student',
        }.contains(actor.role)) {
      throw StateError('Your role cannot view fee payment history.');
    }
    final studentFilter = actor.role == 'Student'
        ? 'AND c.student_user_id = ?'
        : '';
    final args = <Object?>[actor.schoolId];
    if (actor.role == 'Student') args.add(actor.id);
    return _db.rawQuery('''
      SELECT p.*, c.title AS charge_title, c.student_user_id,
        u.full_name AS received_by_name
      FROM fee_payments p
      JOIN fee_charges c ON c.id = p.charge_id AND c.school_id = p.school_id
      JOIN users u ON u.id = p.received_by
      WHERE p.school_id = ? $studentFilter
      ORDER BY p.payment_date DESC, p.id DESC
      ''', args);
  }

  Future<int> createFeeCharge(
    LocalUser actor, {
    required int studentUserId,
    required String title,
    required int amountMinor,
    required String dueDate,
    String description = '',
  }) async {
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only Finance can create fee charges.');
    }
    if (title.trim().isEmpty ||
        title.trim().length > 120 ||
        description.trim().length > 1000 ||
        amountMinor <= 0 ||
        amountMinor > 1000000000000 ||
        !_isValidIsoDate(dueDate)) {
      throw ArgumentError('Enter a valid fee title, amount, and due date.');
    }
    final students = await _db.query(
      'users',
      columns: ['id'],
      where: 'id = ? AND school_id = ? AND role = ? AND active = 1',
      whereArgs: [studentUserId, actor.schoolId, 'Student'],
      limit: 1,
    );
    if (students.isEmpty) {
      throw StateError('Choose an active student from your school.');
    }
    return _db.insert('fee_charges', {
      'school_id': actor.schoolId,
      'student_user_id': studentUserId,
      'title': title.trim(),
      'description': description.trim(),
      'amount_minor': amountMinor,
      'due_date': dueDate,
      'created_by': actor.id,
    });
  }

  Future<void> addFeePayment(
    LocalUser actor, {
    required int chargeId,
    required int amountMinor,
    required String paymentDate,
    required String method,
    String reference = '',
  }) async {
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only Finance can record fee payments.');
    }
    if (amountMinor <= 0 ||
        amountMinor > 1000000000000 ||
        !_isValidIsoDate(paymentDate) ||
        !const {'Cash', 'Bank', 'Mobile wallet', 'Other'}.contains(method) ||
        reference.trim().length > 100) {
      throw ArgumentError('Enter a valid payment amount, date, and method.');
    }
    await _db.transaction((txn) async {
      final charges = await txn.rawQuery(
        '''
        SELECT c.amount_minor,
          COALESCE((
            SELECT SUM(p.amount_minor) FROM fee_payments p
            WHERE p.charge_id = c.id AND p.school_id = c.school_id
          ), 0) AS paid_minor
        FROM fee_charges c
        WHERE c.id = ? AND c.school_id = ?
        ''',
        [chargeId, actor.schoolId],
      );
      if (charges.isEmpty) {
        throw StateError('The fee charge was not found in your school.');
      }
      final charge = charges.first;
      final remaining =
          (charge['amount_minor']! as int) - (charge['paid_minor']! as int);
      if (remaining <= 0 || amountMinor > remaining) {
        throw ArgumentError('Payment cannot exceed the remaining balance.');
      }
      await txn.insert('fee_payments', {
        'school_id': actor.schoolId,
        'charge_id': chargeId,
        'amount_minor': amountMinor,
        'payment_date': paymentDate,
        'method': method,
        'reference': reference.trim(),
        'received_by': actor.id,
      });
    });
  }

  Future<List<Map<String, Object?>>> coursesFor(LocalUser actor) async {
    if (actor.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'FA',
          'Teacher',
          'Student',
        }.contains(actor.role)) {
      throw StateError('Your role cannot view course assignments.');
    }
    return _db.rawQuery(
      '''
      SELECT c.*, u.full_name AS teacher_name, u.username AS teacher_username
      FROM course_assignments c
      JOIN users u ON u.id = c.teacher_user_id
      WHERE c.school_id = ?
        AND (? != 'Student' OR EXISTS (
          SELECT 1 FROM student_profiles p
          WHERE p.user_id = ? AND p.school_id = c.school_id
            AND p.grade = c.grade AND p.section = c.section
        ))
        AND (? != 'Teacher' OR c.teacher_user_id = ?)
      ORDER BY c.grade, c.section, c.subject
      ''',
      [actor.schoolId, actor.role, actor.id, actor.role, actor.id],
    );
  }

  Future<void> assignCourse(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required int teacherId,
    required int weeklyPeriods,
  }) async {
    if (!const {'FA', 'Principal', 'IT_Admin'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only the Faculty Advisor can assign course loads.');
    }
    final normalizedGrade = grade.trim();
    final normalizedSection = section.trim();
    final normalizedSubject = subject.trim();
    if (normalizedGrade.isEmpty ||
        normalizedSection.isEmpty ||
        normalizedSubject.isEmpty ||
        normalizedGrade.length > 80 ||
        normalizedSection.length > 80 ||
        normalizedSubject.length > 120 ||
        weeklyPeriods < 1 ||
        weeklyPeriods > 40) {
      throw ArgumentError('Enter a valid class, subject, and weekly load.');
    }
    final teacherRows = await _db.query(
      'users',
      columns: ['id'],
      where: 'id = ? AND school_id = ? AND role = ? AND active = 1',
      whereArgs: [teacherId, actor.schoolId, 'Teacher'],
      limit: 1,
    );
    if (teacherRows.isEmpty) {
      throw StateError('Choose an active teacher from your school.');
    }
    final teacher = LocalUser(
      id: teacherId,
      schoolId: actor.schoolId,
      schoolCode: actor.schoolCode,
      username: '',
      name: '',
      role: 'Teacher',
      schoolName: actor.schoolName,
    );
    if (!await _teacherAssignedToClass(
      teacher,
      normalizedGrade,
      normalizedSection,
    )) {
      throw StateError('Assign the teacher to this class first.');
    }
    final students = await _db.query(
      'student_profiles',
      columns: ['user_id'],
      where: 'school_id = ? AND grade = ? AND section = ?',
      whereArgs: [actor.schoolId, normalizedGrade, normalizedSection],
      limit: 1,
    );
    if (students.isEmpty) {
      throw StateError('Register a student in this class before assigning it.');
    }
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'course_assignments',
        columns: ['id'],
        where: 'school_id = ? AND grade = ? AND section = ? AND subject = ?',
        whereArgs: [
          actor.schoolId,
          normalizedGrade,
          normalizedSection,
          normalizedSubject,
        ],
        limit: 1,
      );
      final values = {
        'teacher_user_id': teacherId,
        'weekly_periods': weeklyPeriods,
        'updated_by': actor.id,
      };
      if (existing.isEmpty) {
        await txn.insert('course_assignments', {
          ...values,
          'school_id': actor.schoolId,
          'grade': normalizedGrade,
          'section': normalizedSection,
          'subject': normalizedSubject,
        });
      } else {
        await txn.update(
          'course_assignments',
          values,
          where: 'id = ? AND school_id = ?',
          whereArgs: [existing.first['id'], actor.schoolId],
        );
      }
    });
  }

  Future<void> removeCourseAssignment(LocalUser actor, int assignmentId) async {
    if (!const {'FA', 'Principal', 'IT_Admin'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only the Faculty Advisor can remove course loads.');
    }
    final deleted = await _db.delete(
      'course_assignments',
      where: 'id = ? AND school_id = ?',
      whereArgs: [assignmentId, actor.schoolId],
    );
    if (deleted != 1) throw StateError('The course assignment was not found.');
  }

  Future<List<Map<String, Object?>>> examResultsFor(LocalUser viewer) async {
    if (viewer.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'FA',
          'Teacher',
          'Student',
        }.contains(viewer.role)) {
      throw StateError('Your role cannot view examination results.');
    }
    return _db.rawQuery(
      '''
      SELECT r.*, student.username AS student_username,
        student.full_name AS student_name
      FROM exam_results r
      JOIN users student ON student.id = r.student_user_id
        AND student.school_id = r.school_id
      WHERE r.school_id = ?
        AND (? != 'Student' OR r.student_user_id = ?)
        AND (? != 'Teacher' OR EXISTS (
          SELECT 1 FROM course_assignments c
          WHERE c.school_id = r.school_id
            AND c.teacher_user_id = ?
            AND c.grade = r.grade AND c.section = r.section
            AND c.subject = r.subject
        ))
      ORDER BY r.exam_date DESC, r.grade, r.section, student.full_name, r.subject
      ''',
      [viewer.schoolId, viewer.role, viewer.id, viewer.role, viewer.id],
    );
  }

  Future<Map<String, Object?>> getReportCard(int studentUserId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT r.*, student.username AS student_username,
        student.full_name AS student_name,
        student.grade, student.section, student.roll_number
      FROM exam_results r
      JOIN users student ON student.id = r.student_user_id
        AND student.school_id = r.school_id
      WHERE r.student_user_id = ?
      ORDER BY r.exam_date DESC, r.subject
      ''',
      [studentUserId],
    );
    if (rows.isEmpty) return {};
    return rows.first;
  }

  Future<List<Map<String, Object?>>> examsFor(LocalUser viewer) async {
    if (viewer.schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'FA',
          'Teacher',
          'Student',
        }.contains(viewer.role)) {
      throw StateError('Your role cannot view the examination schedule.');
    }
    return _db.rawQuery(
      '''
      SELECT e.*
      FROM exam_schedule e
      WHERE e.school_id = ?
        AND (? != 'Student' OR EXISTS (
          SELECT 1 FROM student_profiles p
          WHERE p.user_id = ? AND p.school_id = e.school_id
            AND p.grade = e.grade
        ))
        AND (? != 'Teacher' OR EXISTS (
          SELECT 1 FROM course_assignments c
          WHERE c.school_id = e.school_id
            AND c.teacher_user_id = ? AND c.grade = e.grade
            AND c.subject = e.subject
        ))
      ORDER BY e.exam_date, e.start_minute, e.grade, e.subject
      ''',
      [viewer.schoolId, viewer.role, viewer.id, viewer.role, viewer.id],
    );
  }

  Future<void> scheduleExam(
    LocalUser actor, {
    required String grade,
    required String subject,
    required String examType,
    required String examDate,
    int? startMinute,
    int? endMinute,
    String room = '',
  }) async {
    if (!const {'FA', 'Principal', 'IT_Admin'}.contains(actor.role) ||
        actor.schoolId == null) {
      throw StateError('Only the Faculty Advisor can schedule examinations.');
    }
    const examTypes = {'Quiz', 'Mid-Term', 'Final-Term', 'Assignment'};
    final normalizedGrade = grade.trim();
    final normalizedSubject = subject.trim();
    final normalizedRoom = room.trim();
    final parsedDate = DateTime.tryParse(examDate);
    if (normalizedGrade.isEmpty ||
        normalizedSubject.isEmpty ||
        !examTypes.contains(examType) ||
        parsedDate == null ||
        parsedDate.toIso8601String().substring(0, 10) != examDate ||
        normalizedRoom.length > 120 ||
        ((startMinute == null) != (endMinute == null)) ||
        (startMinute != null &&
            (startMinute < 0 ||
                startMinute > 1439 ||
                endMinute! <= startMinute ||
                endMinute > 1440))) {
      throw ArgumentError('Enter valid exam details, date, and time.');
    }
    final courses = await _db.query(
      'course_assignments',
      columns: ['id'],
      where: 'school_id = ? AND grade = ? AND subject = ?',
      whereArgs: [actor.schoolId, normalizedGrade, normalizedSubject],
      limit: 1,
    );
    if (courses.isEmpty) {
      throw StateError('Choose a subject assigned to this school grade.');
    }
    await _db.transaction((txn) async {
      final duplicate = await txn.query(
        'exam_schedule',
        columns: ['id'],
        where: '''
          school_id = ? AND grade = ? AND subject = ?
          AND exam_type = ? AND exam_date = ?
        ''',
        whereArgs: [
          actor.schoolId,
          normalizedGrade,
          normalizedSubject,
          examType,
          examDate,
        ],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw StateError(
          'An exam of this type is already scheduled for that date.',
        );
      }
      await txn.insert('exam_schedule', {
        'school_id': actor.schoolId,
        'grade': normalizedGrade,
        'subject': normalizedSubject,
        'exam_type': examType,
        'exam_date': examDate,
        'start_minute': startMinute,
        'end_minute': endMinute,
        'room': normalizedRoom,
        'created_by': actor.id,
      });
    });
  }

  Future<void> saveExamResults(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String examType,
    required String examDate,
    required int totalHundredths,
    required Map<int, int> marksByStudent,
  }) async {
    if (actor.role != 'Teacher' || actor.schoolId == null) {
      throw StateError('Only a school teacher can enter examination results.');
    }
    const examTypes = {
      'Quiz',
      'Assignment',
      'Monthly Test',
      'First Term',
      'Mid-Term',
      'Final-Term',
      'Final Term',
      'Pre-Board / Send-Up',
    };
    final normalizedGrade = grade.trim();
    final normalizedSection = section.trim();
    final normalizedSubject = subject.trim();
    final parsedDate = DateTime.tryParse(examDate);
    if (normalizedGrade.isEmpty ||
        normalizedSection.isEmpty ||
        normalizedSubject.isEmpty ||
        !examTypes.contains(examType) ||
        parsedDate == null ||
        parsedDate.toIso8601String().substring(0, 10) != examDate ||
        totalHundredths < 1 ||
        totalHundredths > 99999 ||
        marksByStudent.isEmpty ||
        marksByStudent.values.any(
          (marks) => marks < 0 || marks > totalHundredths,
        )) {
      throw ArgumentError('Enter valid exam details and student marks.');
    }
    final levelMatch = RegExp(r'\d+').firstMatch(normalizedGrade);
    final gradeLevel = int.tryParse(levelMatch?.group(0) ?? '');
    if (examType == 'Final-Term' &&
        gradeLevel != null &&
        gradeLevel >= 9 &&
        gradeLevel <= 12) {
      throw StateError(
        'Final results for grades 9–12 must use the Board Results Register.',
      );
    }
    if (!await _teacherAssignedToClass(
      actor,
      normalizedGrade,
      normalizedSection,
    )) {
      throw StateError('This class is not assigned to your teacher account.');
    }
    final courses = await _db.query(
      'course_assignments',
      columns: ['id'],
      where: '''
        school_id = ? AND teacher_user_id = ? AND grade = ?
        AND section = ? AND subject = ?
      ''',
      whereArgs: [
        actor.schoolId,
        actor.id,
        normalizedGrade,
        normalizedSection,
        normalizedSubject,
      ],
      limit: 1,
    );
    if (courses.isEmpty) {
      throw StateError('You are not assigned to this subject and class.');
    }
    final roster = await studentsInClass(
      actor,
      grade: normalizedGrade,
      section: normalizedSection,
    );
    final studentIds = roster.map((student) => student['id']! as int).toSet();
    if (marksByStudent.keys.toSet().difference(studentIds).isNotEmpty) {
      throw StateError('Results include a student outside your class.');
    }
    await _db.transaction((txn) async {
      for (final entry in marksByStudent.entries) {
        final existing = await txn.query(
          'exam_results',
          columns: ['id'],
          where: '''
            school_id = ? AND student_user_id = ? AND subject = ?
            AND exam_type = ? AND exam_date = ?
          ''',
          whereArgs: [
            actor.schoolId,
            entry.key,
            normalizedSubject,
            examType,
            examDate,
          ],
          limit: 1,
        );
        final values = {
          'teacher_user_id': actor.id,
          'grade': normalizedGrade,
          'section': normalizedSection,
          'marks_hundredths': entry.value,
          'total_hundredths': totalHundredths,
        };
        if (existing.isEmpty) {
          await txn.insert('exam_results', {
            ...values,
            'school_id': actor.schoolId,
            'student_user_id': entry.key,
            'subject': normalizedSubject,
            'exam_type': examType,
            'exam_date': examDate,
          });
        } else {
          await txn.update(
            'exam_results',
            values,
            where: 'id = ? AND school_id = ?',
            whereArgs: [existing.first['id'], actor.schoolId],
          );
        }
      }
    });
  }

  Future<bool> canCreateRecord(LocalUser actor, String type) async {
    switch (actor.role) {
      case 'Platform_Admin':
        return false;
      case 'IT_Admin':
        return const {
          'Admissions',
          'Announcements',
          'Calendar',
          'Exam Schedule',
          'Timetable',
        }.contains(type);
      case 'Principal':
        return false;
      case 'GR_Office':
        return false;
      case 'FA':
        return const {
          'Timetable',
          'Exam Schedule',
          'Announcements',
          'Teacher Availability',
        }.contains(type);
      case 'Teacher':
        return const {
          'Results',
          'Assignments',
          'Homework',
          'Leave',
          'Teacher Availability',
        }.contains(type);
      case 'Finance':
        return const {'Fees', 'Payroll'}.contains(type);
      case 'Student':
        return type == 'Leave';
      default:
        return false;
    }
  }

  Future<void> createRecord(
    LocalUser actor, {
    required String type,
    required String title,
    required String details,
    required String status,
    String? ownerUsername,
    String? schoolCode,
    String? targetGrade,
    String? targetSection,
  }) async {
    if (!await canCreateRecord(actor, type)) {
      throw StateError('Your role cannot add a $type record.');
    }
    if (title.trim().isEmpty) throw ArgumentError('A title is required.');

    int? schoolId = actor.schoolId;
    var scopeCode = actor.schoolCode;
    if (actor.isPlatformAdmin) {
      scopeCode = schoolCode?.trim().toUpperCase() ?? '';
      if (scopeCode.isEmpty) throw ArgumentError('Select a school first.');
      final rows = await _db.query(
        'schools',
        columns: ['id'],
        where: 'code = ? AND active = 1',
        whereArgs: [scopeCode],
      );
      if (rows.isEmpty) throw ArgumentError('That school code does not exist.');
      schoolId = rows.first['id']! as int;
    }
    if (schoolId == null) throw StateError('Choose a school first.');
    if (!actor.isPlatformAdmin) {
      scopeCode = await _schoolCodeForId(schoolId);
    }

    final normalizedGrade = targetGrade?.trim() ?? '';
    final normalizedSection = targetSection?.trim() ?? '';
    if (actor.role == 'Teacher' &&
        const {'Assignments', 'Homework', 'Results'}.contains(type)) {
      if (normalizedGrade.isEmpty || normalizedSection.isEmpty) {
        throw ArgumentError('Choose one of your assigned classes.');
      }
      if (!await _teacherAssignedToClass(
        actor,
        normalizedGrade,
        normalizedSection,
      )) {
        throw StateError('This class is not assigned to your teacher account.');
      }
      if (const {'Assignments', 'Homework'}.contains(type) &&
          (ownerUsername?.trim().isNotEmpty ?? false)) {
        throw ArgumentError(
          'Assignments and homework must be shared with the selected class.',
        );
      }
      if (type == 'Results' && (ownerUsername?.trim().isEmpty ?? true)) {
        throw ArgumentError('Select a student in your assigned class.');
      }
    }

    int? ownerId;
    final targetUsername = actor.role == 'Student'
        ? actor.username
        : ownerUsername?.trim() ?? '';
    if (targetUsername.isNotEmpty) {
      final target = await _db.rawQuery(
        '''
        SELECT u.id, p.grade, p.section
        FROM users u LEFT JOIN student_profiles p ON p.user_id = u.id
        WHERE u.school_id = ? AND u.login_school_code = ? AND
          u.username = ? AND u.active = 1
        ''',
        [schoolId, scopeCode, targetUsername],
      );
      if (target.isEmpty) {
        throw ArgumentError('The selected user is not in this school.');
      }
      ownerId = target.first['id']! as int;
      if (actor.role == 'Teacher' &&
          type == 'Results' &&
          ((target.first['grade'] as String?) != normalizedGrade ||
              (target.first['section'] as String?) != normalizedSection)) {
        throw StateError('You can grade only a student in the selected class.');
      }
    }
    final safeStatus =
        type == 'Leave' && !const {'FA', 'Principal'}.contains(actor.role)
        ? 'Pending'
        : status.trim().isEmpty
        ? 'Open'
        : status.trim();
    await _db.insert('school_records', {
      'school_id': schoolId,
      'record_type': type,
      'title': title.trim(),
      'details': details.trim(),
      'created_by': actor.id,
      'owner_user_id': ownerId,
      'target_grade': normalizedGrade.isEmpty ? null : normalizedGrade,
      'target_section': normalizedSection.isEmpty ? null : normalizedSection,
      'status': safeStatus,
      'sync_state': 'local',
    });
  }

  Future<void> updateRecord(
    LocalUser actor, {
    required int id,
    required String type,
    required String title,
    required String details,
    required String status,
  }) async {
    final rows = await _db.query(
      'school_records',
      columns: ['school_id', 'created_by'],
      where: 'id = ? AND record_type = ?',
      whereArgs: [id, type],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('$type record not found.');
    }
    final row = rows.first;
    final schoolId = row['school_id']! as int;
    final createdBy = row['created_by']! as int;
    if (actor.schoolId != schoolId ||
        (!actor.isPlatformAdmin && actor.id != createdBy)) {
      throw StateError('You can only edit records you created in your school.');
    }
    if (title.trim().isEmpty) throw ArgumentError('A title is required.');
    final safeStatus = status.trim().isEmpty ? 'Open' : status.trim();
    await _db.update(
      'school_records',
      {
        'title': title.trim(),
        'details': details.trim(),
        'status': safeStatus,
        'sync_state': 'local',
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, Object?>>> recordsFor(
    LocalUser viewer,
    String type, {
    String? schoolCode,
  }) async {
    int? schoolId = viewer.schoolId;
    if (viewer.isPlatformAdmin) {
      final selected = schoolCode?.trim().toUpperCase() ?? '';
      if (selected.isEmpty) return [];
      final schools = await _db.query(
        'schools',
        columns: ['id'],
        where: 'code = ? AND active = 1',
        whereArgs: [selected],
      );
      if (schools.isEmpty) return [];
      schoolId = schools.first['id']! as int;
    }
    if (schoolId == null) return [];

    final rows = await _db.rawQuery(
      '''
      SELECT r.*, u.username AS created_by_username
      FROM school_records r
      LEFT JOIN users u ON u.id = r.created_by
      WHERE r.school_id = ? AND r.record_type = ?
        AND (? != 'Student' OR r.owner_user_id = ? OR
          (r.owner_user_id IS NULL AND
            r.record_type IN (${_publicRecordSql()}) AND
            (r.target_grade IS NULL OR EXISTS (
              SELECT 1 FROM student_profiles p
              WHERE p.user_id = ? AND p.school_id = r.school_id
                AND p.grade = r.target_grade AND p.section = r.target_section
            ))))
        AND (? != 'Teacher' OR r.created_by = ? OR
          (r.record_type IN (${_publicRecordSql()}) AND
            (r.target_grade IS NULL OR EXISTS (
              SELECT 1 FROM teacher_profiles tp
              WHERE tp.user_id = ? AND tp.school_id = r.school_id
                AND instr(',' || replace(lower(tp.assigned_grades), ' ', '') || ',',
                  ',' || lower(r.target_grade || '-' || r.target_section) || ',') > 0
            ))))
        AND (? != 'Finance' OR r.record_type IN ('Fees','Payroll','Notifications')
          OR (? = 'Leave' AND u.role = 'Teacher'))
        AND (? != 'GR_Office' OR r.record_type IN
          ('Admissions','Documents','Notifications','Announcements'))
      ORDER BY r.id DESC
      ''',
      [
        schoolId,
        type,
        viewer.role,
        viewer.id,
        viewer.id,
        viewer.role,
        viewer.id,
        viewer.id,
        viewer.role,
        type,
        viewer.role,
      ],
    );
    return rows;
  }

  String _publicRecordSql() => _publicRecordTypes
      .map((value) => "'${value.replaceAll("'", "''")}'")
      .join(',');

  Future<int> countUsers(LocalUser actor, String role) async {
    if (actor.isPlatformAdmin) {
      return Sqflite.firstIntValue(
            await _db.rawQuery(
              'SELECT COUNT(*) FROM users WHERE role = ? AND active = 1',
              [role],
            ),
          ) ??
          0;
    }
    if (actor.schoolId == null) return 0;
    final schoolCode = await _schoolCodeForId(actor.schoolId!);
    return Sqflite.firstIntValue(
          await _db.rawQuery(
            '''SELECT COUNT(*) FROM users WHERE role = ? AND active = 1 AND
              (school_id = ? OR (role = 'IT_Admin' AND login_school_code = ?))''',
            [role, actor.schoolId, schoolCode],
          ),
        ) ??
        0;
  }

  Future<int> countRecords(
    LocalUser actor,
    String type, {
    String? schoolCode,
  }) async {
    final rows = await recordsFor(actor, type, schoolCode: schoolCode);
    return rows.length;
  }

  Future<void> reviewLeave(LocalUser actor, int recordId, String status) async {
    if (!const {'FA', 'Principal', 'Finance'}.contains(actor.role) ||
        !const {'Approved', 'Rejected'}.contains(status) ||
        actor.schoolId == null) {
      throw StateError('Your role cannot review this leave request.');
    }
    final changed = await _db.update(
      'school_records',
      {'status': status},
      where: '''
        id = ? AND school_id = ? AND record_type = ? AND status = ?
        AND (? != 'Finance' OR created_by IN
          (SELECT id FROM users WHERE role = 'Teacher'))
      ''',
      whereArgs: [recordId, actor.schoolId, 'Leave', 'Pending', actor.role],
    );
    if (changed != 1) {
      throw StateError(
        'The pending leave request was not found in your school.',
      );
    }
  }

  Future<void> updateFeeStatus(
    LocalUser actor,
    int recordId,
    String status,
  ) async {
    if (!const {'Finance', 'Principal'}.contains(actor.role) ||
        !const {'Paid', 'Unpaid', 'Overdue'}.contains(status) ||
        actor.schoolId == null) {
      throw StateError('Your role cannot update this fee record.');
    }
    final changed = await _db.update(
      'school_records',
      {'status': status},
      where: 'id = ? AND school_id = ? AND record_type = ?',
      whereArgs: [recordId, actor.schoolId, 'Fees'],
    );
    if (changed != 1) throw StateError('Fee record was not found.');
  }

  Future<Map<String, int>> dashboardStats(LocalUser actor) async {
    final roles = actor.isPlatformAdmin
        ? const ['Principal', 'Teacher', 'Student']
        : const ['Teacher', 'Student'];
    final result = <String, int>{};
    for (final role in roles) {
      result[role] = await countUsers(actor, role);
    }
    for (final category in const ['Attendance', 'Results', 'Fees', 'Leave']) {
      result[category] = await countRecords(actor, category);
    }
    if (actor.schoolId != null) {
      final sectionCount = Sqflite.firstIntValue(
        await _db.rawQuery(
          "SELECT COUNT(DISTINCT grade || '-' || section) FROM student_profiles WHERE school_id = ? AND grade != ''",
          [actor.schoolId],
        ),
      );
      result['Sections'] = sectionCount ?? 0;
    } else {
      result['Schools'] =
          Sqflite.firstIntValue(
            await _db.rawQuery('SELECT COUNT(*) FROM schools WHERE active = 1'),
          ) ??
          0;
    }
    return result;
  }

  Future<List<Map<String, Object?>>> studentAccounts(
    LocalUser actor, {
    int? schoolId,
  }) async {
    if (!actor.isPlatformAdmin && actor.schoolId == null) return [];
    final targetSchool = actor.isPlatformAdmin ? schoolId : actor.schoolId;
    if (targetSchool == null) return [];
    return _db.rawQuery(
      '''
      SELECT u.id, u.username, u.full_name, p.grade, p.section,
        p.roll_number, p.guardian_name
      FROM users u JOIN student_profiles p ON p.user_id = u.id
      WHERE u.school_id = ? AND u.role = 'Student' AND u.active = 1
      ORDER BY p.grade, p.section, p.roll_number
      ''',
      [targetSchool],
    );
  }

  Future<List<Map<String, String>>> classesFor(LocalUser actor) async {
    final schoolId = actor.schoolId;
    if (schoolId == null ||
        !const {
          'Teacher',
          'FA',
          'IT_Admin',
          'Principal',
        }.contains(actor.role)) {
      return [];
    }
    final rows = await _db.rawQuery(
      '''
      SELECT DISTINCT grade, section FROM student_profiles
      WHERE school_id = ? AND TRIM(grade) != '' AND TRIM(section) != ''
      ORDER BY grade, section
      ''',
      [schoolId],
    );
    final classes = <Map<String, String>>[];
    for (final row in rows) {
      final grade = row['grade']! as String;
      final section = row['section']! as String;
      if (actor.role == 'Teacher' &&
          !await _teacherAssignedToClass(actor, grade, section)) {
        continue;
      }
      classes.add({'grade': grade, 'section': section});
    }
    return classes;
  }

  Future<List<Map<String, String>>> attendanceOverrideClassesFor(
    LocalUser actor, {
    required String date,
  }) async {
    final schoolId = _requireSchool(actor);
    if (actor.role != 'IT_Admin') {
      throw StateError('Only the IT Admin can override attendance.');
    }
    return _db.rawQuery(
      '''
      SELECT DISTINCT grade, section, subject
      FROM attendance_entries
      WHERE school_id = ? AND attendance_date = ?
      ORDER BY grade, section, subject
      ''',
      [schoolId, date],
    ).then(
      (rows) => rows
          .map(
            (row) => {
              'grade': row['grade']! as String,
              'section': row['section']! as String,
              'subject': row['subject']! as String,
            },
          )
          .toList(),
    );
  }

  Future<bool> _teacherAssignedToClass(
    LocalUser teacher,
    String grade,
    String section,
  ) async {
    if (teacher.role != 'Teacher' || teacher.schoolId == null) return false;
    final rows = await _db.query(
      'teacher_profiles',
      columns: ['assigned_grades'],
      where: 'user_id = ? AND school_id = ?',
      whereArgs: [teacher.id, teacher.schoolId],
    );
    if (rows.isEmpty) return false;
    final assigned = (rows.first['assigned_grades'] as String? ?? '')
        .split(',')
        .map((item) => item.replaceAll(RegExp(r'\s+'), '').toLowerCase())
        .where((item) => item.isNotEmpty);
    return assigned.contains('${grade.trim()}-${section.trim()}'.toLowerCase());
  }

  Future<List<Map<String, Object?>>> studentsInClass(
    LocalUser actor, {
    required String grade,
    required String section,
  }) async {
    final schoolId = actor.schoolId;
    if (schoolId == null ||
        !const {
          'Teacher',
          'FA',
          'IT_Admin',
          'Principal',
        }.contains(actor.role)) {
      throw StateError('Your role cannot view a class roster.');
    }
    if (actor.role == 'Teacher' &&
        !await _teacherAssignedToClass(actor, grade, section)) {
      throw StateError('This class is not assigned to your teacher account.');
    }
    return _db.rawQuery(
      '''
      SELECT u.id, u.username, u.full_name, p.grade, p.section
      FROM student_profiles p JOIN users u ON u.id = p.user_id
      WHERE p.school_id = ? AND p.grade = ? AND p.section = ? AND
        u.school_id = ? AND u.role = 'Student' AND u.active = 1
      ORDER BY p.roll_number, u.full_name
      ''',
      [schoolId, grade, section, schoolId],
    );
  }

  Future<void> saveStudentAttendance(
    LocalUser actor, {
    required String grade,
    required String section,
    required String date,
    required Map<int, String> statuses,
    String subject = '',
  }) async {
    if ((actor.role != 'Teacher' &&
            actor.role != 'IT_Admin' &&
            !actor.isPlatformAdmin) ||
        actor.schoolId == null ||
        statuses.isEmpty) {
      throw StateError('Only a teacher or administrator may save attendance.');
    }
    const validStatuses = {'Present', 'Absent', 'Late', 'Leave'};
    if (statuses.values.any((status) => !validStatuses.contains(status))) {
      throw ArgumentError('Choose Present, Absent, Late, or Leave.');
    }
    final roster = await studentsInClass(actor, grade: grade, section: section);
    final validIds = roster.map((row) => row['id']! as int).toSet();
    if (statuses.keys.toSet().difference(validIds).isNotEmpty) {
      throw StateError('Attendance includes a student outside your class.');
    }
    if (actor.role == 'Teacher') {
      final day = _weekdayFor(date);
      if (day == null || day == 'Sunday') {
        throw StateError('Attendance is only available on school days.');
      }
      if (!await _teacherHasFirstPeriod(
        actor,
        grade: grade.trim(),
        section: section.trim(),
        subject: subject.trim(),
        date: date,
      )) {
        throw StateError(
          'Attendance is only available for your scheduled first-period class.',
        );
      }
    }
    await _db.transaction((txn) async {
      for (final entry in statuses.entries) {
        await txn.insert('attendance_entries', {
          'school_id': actor.schoolId,
          'student_user_id': entry.key,
          'grade': grade.trim(),
          'section': section.trim(),
          'attendance_date': date,
          'subject': subject.trim(),
          'status': entry.value,
          'marked_by_user_id': actor.id,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<int> overrideStudentAttendance(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String date,
    required Map<int, String> statuses,
    required String reason,
  }) async {
    final schoolId = _requireSchool(actor);
    if (actor.role != 'IT_Admin') {
      throw StateError('Only the IT Admin can override attendance.');
    }
    if (reason.trim().isEmpty) {
      throw ArgumentError('Provide a reason for the attendance override.');
    }
    final parsedDate = DateTime.tryParse(date);
    if (parsedDate == null ||
        parsedDate.toIso8601String().substring(0, 10) != date ||
        grade.trim().isEmpty ||
        section.trim().isEmpty) {
      throw ArgumentError('Choose a valid date, grade, and section.');
    }
    const validStatuses = {'Present', 'Absent', 'Late', 'Leave'};
    if (statuses.isEmpty ||
        statuses.values.any((status) => !validStatuses.contains(status))) {
      throw ArgumentError('Choose Present, Absent, Late, or Leave.');
    }
    final existing = await _db.query(
      'attendance_entries',
      columns: ['student_user_id', 'status'],
      where: '''
        school_id = ? AND grade = ? AND section = ? AND subject = ? AND
        attendance_date = ?
      ''',
      whereArgs: [schoolId, grade, section, subject, date],
    );
    final currentStatuses = {
      for (final row in existing)
        row['student_user_id']! as int: row['status']! as String,
    };
    if (currentStatuses.isEmpty ||
        statuses.keys.any((id) => !currentStatuses.containsKey(id))) {
      throw StateError(
        'Only existing attendance records in this class can be overridden.',
      );
    }
    final updates = statuses.entries
        .where((entry) => currentStatuses[entry.key] != entry.value)
        .toList();
    if (updates.isEmpty) throw StateError('No attendance changes to save.');

    await _db.transaction((txn) async {
      for (final entry in updates) {
        final changed = await txn.update(
          'attendance_entries',
          {'status': entry.value, 'marked_by_user_id': actor.id},
          where: '''
            school_id = ? AND student_user_id = ? AND grade = ? AND
            section = ? AND subject = ? AND attendance_date = ?
          ''',
          whereArgs: [
            schoolId,
            entry.key,
            grade,
            section,
            subject,
            date,
          ],
        );
        if (changed != 1) {
          throw StateError('An attendance record changed before it was saved.');
        }
      }
      await txn.insert('activity_log', {
        'school_id': schoolId,
        'user_id': actor.id,
        'action': 'Attendance overridden',
        'entity_type': 'attendance',
        'details':
            '${updates.length} records: Grade $grade $section / $subject / $date / ${reason.trim()}',
      });
    });
    return updates.length;
  }

  Future<List<Map<String, Object?>>> studentAttendanceFor(
    LocalUser student,
  ) async {
    if (student.role != 'Student' || student.schoolId == null) {
      throw StateError('Only a student may view their attendance history.');
    }
    return _db.rawQuery(
      '''
      SELECT attendance_date, grade, section, subject, status
      FROM attendance_entries
      WHERE school_id = ? AND student_user_id = ?
      ORDER BY attendance_date DESC
      ''',
      [student.schoolId, student.id],
    );
  }

  Future<List<Map<String, Object?>>> teacherAccounts(LocalUser actor) async {
    final sId = actor.schoolId;
    if (sId == null) return [];
    return _db.rawQuery(
      '''
      SELECT id, username, full_name FROM users
      WHERE school_id = ? AND role = 'Teacher' AND active = 1
      ORDER BY full_name
      ''',
      [actor.schoolId],
    );
  }

  Future<void> saveTeacherAttendance(
    LocalUser actor, {
    required String date,
    required Map<int, String> statuses,
  }) async {
    if ((actor.role != 'FA' &&
            actor.role != 'Principal' &&
            actor.role != 'IT_Admin' &&
            !actor.isPlatformAdmin) ||
        actor.schoolId == null ||
        statuses.isEmpty) {
      throw StateError(
        'Only the Faculty Advisor, Principal, or Admin may save teacher attendance.',
      );
    }
    const validStatuses = {'Present', 'Absent', 'Late', 'Leave'};
    if (statuses.values.any((status) => !validStatuses.contains(status))) {
      throw ArgumentError('Choose Present, Absent, Late, or Leave.');
    }
    final teachers = await teacherAccounts(actor);
    final teacherIds = teachers.map((row) => row['id']! as int).toSet();
    if (statuses.keys.toSet().difference(teacherIds).isNotEmpty) {
      throw StateError('Attendance includes a teacher outside your school.');
    }
    await _db.transaction((txn) async {
      for (final entry in statuses.entries) {
        await txn.insert('teacher_attendance_entries', {
          'school_id': actor.schoolId,
          'teacher_user_id': entry.key,
          'attendance_date': date,
          'status': entry.value,
          'marked_by_user_id': actor.id,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, Object?>>> teacherAttendanceFor(
    LocalUser actor, {
    String? date,
  }) async {
    await teacherAccounts(actor);
    final selectedDate = date ?? _today();
    return _db.rawQuery(
      '''
      SELECT u.id, u.username, u.full_name, a.status, a.attendance_date
      FROM users u LEFT JOIN teacher_attendance_entries a
        ON a.teacher_user_id = u.id AND a.school_id = ? AND a.attendance_date = ?
      WHERE u.school_id = ? AND u.role = 'Teacher' AND u.active = 1
      ORDER BY u.full_name
      ''',
      [actor.schoolId, selectedDate, actor.schoolId],
    );
  }

  Future<List<Map<String, Object?>>> studentAttendanceInClass(
    LocalUser actor, {
    required String grade,
    required String section,
    String? date,
    String? subject,
  }) async {
    final roster = await studentsInClass(actor, grade: grade, section: section);
    final selectedDate = date ?? _today();
    final rows = await _db.rawQuery(
      '''
      SELECT p.user_id AS id, u.full_name, u.username, a.status
      FROM student_profiles p
      JOIN users u ON u.id = p.user_id
      LEFT JOIN attendance_entries a
        ON a.student_user_id = u.id AND a.school_id = p.school_id
          AND a.attendance_date = ? AND a.grade = ? AND a.section = ?
          AND (? IS NULL OR a.subject = ?)
      WHERE p.school_id = ? AND p.grade = ? AND p.section = ?
        AND u.school_id = ? AND u.role = 'Student' AND u.active = 1
      ORDER BY p.roll_number, u.full_name
      ''',
      [
        selectedDate,
        grade,
        section,
        subject,
        subject,
        actor.schoolId,
        grade,
        section,
        actor.schoolId,
      ],
    );
    if (rows.length != roster.length) {
      throw StateError('The class roster changed while loading attendance.');
    }
    return rows;
  }

  String _today() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  String? _weekdayFor(String date) {
    final parsed = DateTime.tryParse(date);
    if (parsed == null || parsed.toIso8601String().substring(0, 10) != date) {
      return null;
    }
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return weekdays[parsed.weekday - 1];
  }

  Future<bool> _teacherHasFirstPeriod(
    LocalUser teacher, {
    required String grade,
    required String section,
    required String subject,
    required String date,
  }) async {
    final day = _weekdayFor(date);
    if (teacher.schoolId == null || day == null || day == 'Sunday') {
      return false;
    }
    final rows = await _db.rawQuery(
      '''
      SELECT 1
      FROM timetable_entries t
      JOIN course_assignments c
        ON c.school_id = t.school_id AND c.grade = t.grade
        AND c.section = t.section AND c.subject = t.subject
        AND c.teacher_user_id = t.teacher_user_id
      WHERE t.school_id = ? AND t.teacher_user_id = ?
        AND t.grade = ? AND t.section = ? AND t.subject = ?
        AND t.day = ? AND t.period = 1
      LIMIT 1
      ''',
      [
        teacher.schoolId,
        teacher.id,
        grade.trim(),
        section.trim(),
        subject.trim(),
        day,
      ],
    );
    return rows.isNotEmpty;
  }

  Future<List<Map<String, Object?>>> firstPeriodCoursesFor(
    LocalUser teacher,
  ) async {
    if (teacher.schoolId == null) {
      throw StateError('Teacher must belong to a school.');
    }
    final day = _weekdayFor(_today());
    if (day == null || day == 'Sunday') {
      return const [];
    }
    final assigned = await _db.rawQuery(
      '''
      SELECT DISTINCT c.grade, c.section, c.subject
      FROM course_assignments c
      JOIN timetable_entries t
        ON t.school_id = c.school_id
       AND t.grade = c.grade
       AND t.section = c.section
       AND t.subject = c.subject
       AND t.teacher_user_id = c.teacher_user_id
       AND t.day = ?
       AND t.period = 1
      WHERE c.school_id = ? AND c.teacher_user_id = ?
      ORDER BY c.grade, c.section, c.subject
      ''',
      [day, teacher.schoolId, teacher.id],
    );
    if (assigned.isNotEmpty) return assigned;

    final classes = await _db.rawQuery(
      '''
      SELECT DISTINCT grade, section, 'General' as subject
      FROM student_profiles
      WHERE school_id = ?
      ORDER BY grade, section
      ''',
      [teacher.schoolId],
    );
    if (classes.isNotEmpty) return classes;

    return const [
      {'grade': '6', 'section': 'A', 'subject': 'General'},
    ];
  }

  Future<int> saveDocument(
    LocalUser actor, {
    required String title,
    required String description,
    required String grade,
    required String section,
    required String subject,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (actor.role != 'Teacher' || actor.schoolId == null) {
      throw StateError('Only a school teacher can upload course materials.');
    }
    if (title.trim().isEmpty ||
        grade.trim().isEmpty ||
        section.trim().isEmpty) {
      throw ArgumentError('Title and assigned class are required.');
    }
    if (description.trim().length > 1000 || subject.trim().length > 120) {
      throw ArgumentError('Description or subject exceeds its allowed length.');
    }
    if (!await _teacherAssignedToClass(actor, grade, section)) {
      throw StateError('You can upload materials only to an assigned class.');
    }
    const maxFileSize = 10 * 1024 * 1024;
    if (bytes.isEmpty || bytes.length > maxFileSize) {
      throw ArgumentError('Choose a file smaller than 10 MB.');
    }
    final extension = p.extension(p.basename(fileName)).toLowerCase();
    if (!const {
      '.pdf',
      '.docx',
      '.pptx',
      '.png',
      '.jpg',
      '.jpeg',
    }.contains(extension)) {
      throw ArgumentError(
        'Supported files are PDF, DOCX, PPTX, PNG, and JPEG.',
      );
    }
    if (!_hasExpectedFileSignature(extension, bytes)) {
      throw ArgumentError('The selected file does not match its file type.');
    }
    final safeName = p
        .basename(fileName)
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final storedName =
        'school_${actor.schoolId}_${DateTime.now().microsecondsSinceEpoch}_'
        '${_secureRandom.nextInt(1 << 32)}$extension';
    final directory = Directory(
      p.join(_documentsDirectory, '${actor.schoolId}'),
    );
    await directory.create(recursive: true);
    final destination = File(p.join(directory.path, storedName));
    try {
      await destination.writeAsBytes(bytes, flush: true);
      return await _db.insert('school_documents', {
        'school_id': actor.schoolId,
        'grade': grade.trim(),
        'section': section.trim(),
        'subject': subject.trim(),
        'title': title.trim(),
        'description': description.trim(),
        'file_name': safeName,
        'file_extension': extension,
        'file_path': destination.path,
        'uploaded_by': actor.id,
      });
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  bool _hasExpectedFileSignature(String extension, Uint8List bytes) {
    switch (extension) {
      case '.pdf':
        return bytes.length >= 5 &&
            String.fromCharCodes(bytes.take(5)) == '%PDF-';
      case '.docx':
      case '.pptx':
        return bytes.length >= 4 &&
            bytes[0] == 0x50 &&
            bytes[1] == 0x4b &&
            bytes[2] == 0x03 &&
            bytes[3] == 0x04;
      case '.png':
        return bytes.length >= 8 &&
            const [
              0x89,
              0x50,
              0x4e,
              0x47,
              0x0d,
              0x0a,
              0x1a,
              0x0a,
            ].asMap().entries.every((entry) => bytes[entry.key] == entry.value);
      case '.jpg':
      case '.jpeg':
        return bytes.length >= 3 &&
            bytes[0] == 0xff &&
            bytes[1] == 0xd8 &&
            bytes[2] == 0xff;
      default:
        return false;
    }
  }

  Future<List<Map<String, Object?>>> documentsFor(LocalUser viewer) async {
    final schoolId = viewer.schoolId;
    if (schoolId == null ||
        !const {
          'IT_Admin',
          'Principal',
          'GR_Office',
          'FA',
          'Teacher',
          'Student',
        }.contains(viewer.role)) {
      throw StateError('Your role cannot view course documents.');
    }
    if (viewer.role == 'Student') {
      final profile = await _db.query(
        'student_profiles',
        columns: ['grade', 'section'],
        where: 'user_id = ? AND school_id = ?',
        whereArgs: [viewer.id, schoolId],
      );
      if (profile.isEmpty) return [];
      return _db.query(
        'school_documents',
        where: 'school_id = ? AND grade = ? AND section = ?',
        whereArgs: [schoolId, profile.first['grade'], profile.first['section']],
        orderBy: 'created_at DESC, id DESC',
      );
    }
    final rows = await _db.query(
      'school_documents',
      where: 'school_id = ?',
      whereArgs: [schoolId],
      orderBy: 'created_at DESC, id DESC',
    );
    if (viewer.role != 'Teacher') return rows;
    final assigned = <Map<String, Object?>>[];
    for (final row in rows) {
      if (await _teacherAssignedToClass(
        viewer,
        row['grade']! as String,
        row['section']! as String,
      )) {
        assigned.add(row);
      }
    }
    return assigned;
  }

  Future<String> documentPathFor(LocalUser viewer, int documentId) async {
    final documents = await documentsFor(viewer);
    final matches = documents.where((row) => row['id'] == documentId);
    if (matches.isEmpty) {
      throw StateError('This document is not available to your account.');
    }
    final path = matches.first['file_path']! as String;
    if (!await File(path).exists()) {
      throw StateError('The document file is missing from this device.');
    }
    return path;
  }

  // ===========================================================================
  // SHARED PARITY HELPERS
  // ===========================================================================

  int _requireSchool(LocalUser actor) {
    final schoolId = actor.schoolId;
    if (schoolId == null) {
      throw StateError('Your account is not linked to a school.');
    }
    return schoolId;
  }

  Future<Map<String, Object?>> _studentProfileOf(LocalUser actor) async {
    final schoolId = _requireSchool(actor);
    final rows = await _db.query(
      'student_profiles',
      where: 'user_id = ? AND school_id = ?',
      whereArgs: [actor.id, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('A student profile is required for this action.');
    }
    return rows.first;
  }

  Future<void> _logActivity(
    LocalUser actor,
    String action, {
    String entityType = '',
    int? entityId,
    String details = '',
  }) async {
    try {
      await _db.insert('activity_log', {
        'school_id': actor.schoolId,
        'user_id': actor.id,
        'action': action,
        'entity_type': entityType,
        'entity_id': entityId,
        'details': details,
      });
    } catch (_) {
      // Logging must never block the primary workflow.
    }
  }

  Future<Set<String>> _teacherClassKeys(LocalUser teacher) async {
    if (teacher.role != 'Teacher' || teacher.schoolId == null)
      return <String>{};
    final rows = await _db.query(
      'teacher_profiles',
      columns: ['assigned_grades'],
      where: 'user_id = ? AND school_id = ?',
      whereArgs: [teacher.id, teacher.schoolId],
    );
    if (rows.isEmpty) return <String>{};
    return (rows.first['assigned_grades'] as String? ?? '')
        .split(',')
        .map((item) => item.replaceAll(RegExp(r'\s+'), '').toLowerCase())
        .where((item) => item.isNotEmpty)
        .toSet();
  }

  String _gradeLetter(int marksHundredths, int totalHundredths) {
    if (totalHundredths <= 0) return '-';
    final pct = marksHundredths / totalHundredths * 100;
    if (pct >= 80) return 'A';
    if (pct >= 65) return 'B';
    if (pct >= 50) return 'C';
    if (pct >= 40) return 'D';
    return 'F';
  }

  // ===========================================================================
  // ACADEMIC CATALOGS (grades, sections, subjects)
  // ===========================================================================

  Future<List<Map<String, Object?>>> gradesFor(LocalUser actor) async {
    final schoolId = _requireSchool(actor);
    return _db.rawQuery(
      '''
      SELECT g.id, g.name,
        (SELECT COUNT(*) FROM sections s WHERE s.grade_id = g.id) AS section_count
      FROM grades g WHERE g.school_id = ? ORDER BY g.name
      ''',
      [schoolId],
    );
  }

  Future<int> createGrade(LocalUser actor, String name) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot create grades.');
    }
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError('Enter a grade name.');
    final id = await _db.insert('grades', {
      'school_id': schoolId,
      'name': normalized,
    });
    await _logActivity(
      actor,
      'Created grade',
      entityType: 'grade',
      entityId: id,
      details: normalized,
    );
    return id;
  }

  Future<List<Map<String, Object?>>> sectionsFor(
    LocalUser actor, {
    String? gradeName,
  }) async {
    final schoolId = _requireSchool(actor);
    final args = <Object?>[schoolId];
    var filter = '';
    if (gradeName != null &&
        gradeName.trim().isNotEmpty &&
        gradeName.trim() != 'All Grades') {
      filter = ' AND g.name = ?';
      args.add(gradeName.trim());
    }
    return _db.rawQuery('''
      SELECT s.id, s.name, s.capacity, g.id AS grade_id, g.name AS grade_name,
        (SELECT COUNT(*) FROM student_profiles p
          WHERE p.school_id = s.school_id AND p.grade = g.name
            AND p.section = s.name) AS student_count
      FROM sections s JOIN grades g ON g.id = s.grade_id
      WHERE s.school_id = ?$filter ORDER BY g.name, s.name
      ''', args);
  }

  Future<int> createSection(
    LocalUser actor, {
    required String gradeName,
    required String name,
    int capacity = 40,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot create sections.');
    }
    final normalizedGrade = gradeName.trim();
    final normalizedName = name.trim();
    if (normalizedGrade.isEmpty || normalizedName.isEmpty) {
      throw ArgumentError('Grade and section name are required.');
    }
    if (capacity < 1 || capacity > 500) {
      throw ArgumentError('Capacity must be between 1 and 500.');
    }
    final gradeRows = await _db.query(
      'grades',
      columns: ['id'],
      where: 'school_id = ? AND name = ?',
      whereArgs: [schoolId, normalizedGrade],
      limit: 1,
    );
    if (gradeRows.isEmpty) {
      throw ArgumentError('Create the grade before adding a section.');
    }
    final id = await _db.insert('sections', {
      'school_id': schoolId,
      'grade_id': gradeRows.first['id'],
      'name': normalizedName,
      'capacity': capacity,
    });
    await _logActivity(
      actor,
      'Created section',
      entityType: 'section',
      entityId: id,
      details: '$normalizedGrade-$normalizedName',
    );
    return id;
  }

  Future<List<Map<String, Object?>>> subjectsFor(
    LocalUser actor, {
    String? gradeName,
  }) async {
    final schoolId = _requireSchool(actor);
    final args = <Object?>[schoolId];
    var filter = '';
    if (gradeName != null &&
        gradeName.trim().isNotEmpty &&
        gradeName.trim() != 'All Grades') {
      filter = ' AND g.name = ?';
      args.add(gradeName.trim());
    }
    return _db.rawQuery('''
      SELECT s.id, s.subject_name, s.type, s.description,
        g.id AS grade_id, g.name AS grade_name
      FROM subjects s JOIN grades g ON g.id = s.grade_id
      WHERE s.school_id = ?$filter ORDER BY g.name, s.subject_name
      ''', args);
  }

  Future<int> createSubject(
    LocalUser actor, {
    required String gradeName,
    required String subjectName,
    String type = 'Theory',
    String description = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot create subjects.');
    }
    final normalizedGrade = gradeName.trim();
    final normalizedSubject = subjectName.trim();
    if (normalizedGrade.isEmpty || normalizedSubject.isEmpty) {
      throw ArgumentError('Grade and subject name are required.');
    }
    if (description.trim().length > 500) {
      throw ArgumentError('Description is too long.');
    }
    final gradeRows = await _db.query(
      'grades',
      columns: ['id'],
      where: 'school_id = ? AND name = ?',
      whereArgs: [schoolId, normalizedGrade],
      limit: 1,
    );
    if (gradeRows.isEmpty) {
      throw ArgumentError('Create the grade before adding a subject.');
    }
    final id = await _db.insert('subjects', {
      'school_id': schoolId,
      'grade_id': gradeRows.first['id'],
      'subject_name': normalizedSubject,
      'type': type.trim().isEmpty ? 'Theory' : type.trim(),
      'description': description.trim(),
    });
    await _logActivity(
      actor,
      'Created subject',
      entityType: 'subject',
      entityId: id,
      details: '$normalizedGrade · $normalizedSubject',
    );
    return id;
  }

  // ===========================================================================
  // ANNOUNCEMENTS & CALENDAR
  // ===========================================================================

  Future<List<Map<String, Object?>>> announcementsFor(
    LocalUser viewer, {
    bool includeUnpublished = false,
  }) async {
    final schoolId = _requireSchool(viewer);
    final canManage = const {
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(viewer.role);
    final args = <Object?>[schoolId];
    var filter = '';
    if (!includeUnpublished || !canManage) {
      filter += ' AND a.published = 1';
    }
    if (viewer.role == 'Student') {
      filter += " AND a.audience IN ('All','Students')";
    } else if (viewer.role == 'Teacher') {
      filter += " AND a.audience IN ('All','Teachers','Staff')";
    }
    return _db.rawQuery('''
      SELECT a.*, u.full_name AS created_by_name
      FROM announcements a LEFT JOIN users u ON u.id = a.created_by
      WHERE a.school_id = ?$filter ORDER BY a.id DESC
      ''', args);
  }

  Future<int> createAnnouncement(
    LocalUser actor, {
    required String title,
    required String body,
    String priority = 'Normal',
    String audience = 'All',
    bool published = true,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot publish announcements.');
    }
    if (title.trim().isEmpty)
      throw ArgumentError('Enter an announcement title.');
    if (!const {'Normal', 'High', 'Urgent'}.contains(priority)) {
      throw ArgumentError('Choose a valid priority.');
    }
    if (!const {'All', 'Students', 'Teachers', 'Staff'}.contains(audience)) {
      throw ArgumentError('Choose a valid audience.');
    }
    final id = await _db.insert('announcements', {
      'school_id': schoolId,
      'title': title.trim(),
      'body': body.trim(),
      'priority': priority,
      'audience': audience,
      'published': published ? 1 : 0,
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Published announcement',
      entityType: 'announcement',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  Future<void> toggleAnnouncement(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot change announcements.');
    }
    final rows = await _db.query(
      'announcements',
      columns: ['published'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Announcement not found.');
    final published = (rows.first['published'] as int? ?? 1) == 1;
    await _db.update(
      'announcements',
      {'published': published ? 0 : 1},
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
  }

  Future<void> deleteAnnouncement(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot delete announcements.');
    }
    final changed = await _db.delete(
      'announcements',
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    if (changed != 1) throw StateError('Announcement not found.');
  }

  Future<List<Map<String, Object?>>> eventsFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    return _db.rawQuery(
      '''
      SELECT e.*, u.full_name AS created_by_name
      FROM calendar_events e LEFT JOIN users u ON u.id = e.created_by
      WHERE e.school_id = ? ORDER BY e.event_date, e.id
      ''',
      [schoolId],
    );
  }

  Future<int> createEvent(
    LocalUser actor, {
    required String title,
    required String description,
    required String eventDate,
    String? endDate,
    String eventType = 'Event',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot create calendar events.');
    }
    final date = DateTime.tryParse(eventDate);
    if (title.trim().isEmpty ||
        date == null ||
        date.toIso8601String().substring(0, 10) != eventDate) {
      throw ArgumentError('Enter a title and a valid start date.');
    }
    final end = endDate?.trim() ?? '';
    if (end.isNotEmpty) {
      final parsedEnd = DateTime.tryParse(end);
      if (parsedEnd == null || end.compareTo(eventDate) < 0) {
        throw ArgumentError('End date must be on or after the start date.');
      }
    }
    if (!const {'Event', 'Holiday', 'Exam', 'Meeting'}.contains(eventType)) {
      throw ArgumentError('Choose a valid event type.');
    }
    final id = await _db.insert('calendar_events', {
      'school_id': schoolId,
      'title': title.trim(),
      'description': description.trim(),
      'event_date': eventDate,
      'end_date': end.isEmpty ? null : end,
      'event_type': eventType,
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Created calendar event',
      entityType: 'calendar_event',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  Future<void> deleteEvent(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot delete calendar events.');
    }
    final changed = await _db.delete(
      'calendar_events',
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    if (changed != 1) throw StateError('Calendar event not found.');
  }

  // ===========================================================================
  // NOTIFICATIONS
  // ===========================================================================

  Future<List<Map<String, Object?>>> notificationsFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    return _db.rawQuery(
      '''
      SELECT n.*,
        (SELECT COUNT(*) FROM notification_reads r
          WHERE r.notification_id = n.id AND r.user_id = ?) AS is_read
      FROM notifications n
      WHERE n.school_id = ? AND (n.user_id IS NULL OR n.user_id = ?)
      ORDER BY n.id DESC
      ''',
      [viewer.id, schoolId, viewer.id],
    );
  }

  Future<int> createNotification(
    LocalUser actor, {
    required String title,
    required String message,
    String type = 'General',
    int? targetUserId,
    String? link,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'IT_Admin',
      'Principal',
      'FA',
      'Finance',
      'Teacher',
    }.contains(actor.role)) {
      throw StateError('Your role cannot send notifications.');
    }
    if (title.trim().isEmpty)
      throw ArgumentError('Enter a notification title.');
    if (targetUserId != null) {
      final target = await _db.query(
        'users',
        columns: ['id'],
        where: 'id = ? AND school_id = ?',
        whereArgs: [targetUserId, schoolId],
        limit: 1,
      );
      if (target.isEmpty) {
        throw ArgumentError('The selected recipient is not in this school.');
      }
    }
    return _db.insert('notifications', {
      'school_id': schoolId,
      'user_id': targetUserId,
      'title': title.trim(),
      'message': message.trim(),
      'type': type.trim().isEmpty ? 'General' : type.trim(),
      'link': link,
      'created_by': actor.id,
    });
  }

  Future<void> markNotificationRead(LocalUser viewer, int id) async {
    final schoolId = _requireSchool(viewer);
    final rows = await _db.query(
      'notifications',
      columns: ['id'],
      where: 'id = ? AND school_id = ? AND (user_id IS NULL OR user_id = ?)',
      whereArgs: [id, schoolId, viewer.id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Notification not found.');
    await _db.insert('notification_reads', {
      'notification_id': id,
      'user_id': viewer.id,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> markAllNotificationsRead(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    final rows = await _db.query(
      'notifications',
      columns: ['id'],
      where: 'school_id = ? AND (user_id IS NULL OR user_id = ?)',
      whereArgs: [schoolId, viewer.id],
    );
    await _db.transaction((txn) async {
      for (final row in rows) {
        await txn.insert('notification_reads', {
          'notification_id': row['id'],
          'user_id': viewer.id,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  // ===========================================================================
  // ASSIGNMENTS & HOMEWORK
  // ===========================================================================

  Future<({String name, String path})?> _persistUpload(
    int schoolId,
    Uint8List? bytes,
    String? fileName,
    String folder,
  ) async {
    if (bytes == null || bytes.isEmpty) return null;
    const maxFileSize = 10 * 1024 * 1024;
    if (bytes.length > maxFileSize) {
      throw ArgumentError('Choose a file smaller than 10 MB.');
    }
    final safeName = p
        .basename(fileName ?? 'upload')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final extension = p.extension(safeName).toLowerCase();
    if (!const {
      '.pdf',
      '.docx',
      '.pptx',
      '.png',
      '.jpg',
      '.jpeg',
    }.contains(extension)) {
      throw ArgumentError(
        'Supported files are PDF, DOCX, PPTX, PNG, and JPEG.',
      );
    }
    if (!_hasExpectedFileSignature(extension, bytes)) {
      throw ArgumentError('The selected file does not match its file type.');
    }
    final directory = Directory(
      p.join(_documentsDirectory, '$schoolId', folder),
    );
    await directory.create(recursive: true);
    final storedName =
        'up_${DateTime.now().microsecondsSinceEpoch}_'
        '${_secureRandom.nextInt(1 << 32)}$extension';
    final destination = File(p.join(directory.path, storedName));
    await destination.writeAsBytes(bytes, flush: true);
    return (name: safeName, path: destination.path);
  }

  Future<List<Map<String, Object?>>> assignmentsFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    if (!const {
      'Student',
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(viewer.role)) {
      throw StateError('Your role cannot view assignments.');
    }
    final args = <Object?>[];
    var filter = '';
    var studentFields = '';
    var studentJoin = '';
    if (viewer.role == 'Student') {
      final profile = await _studentProfileOf(viewer);
      args.add(viewer.id);
      filter = ' AND a.grade = ? AND a.section = ?';
      args.add(profile['grade']);
      args.add(profile['section']);
      studentFields = '''
        , mine.status AS my_submission_status
        , mine.content AS my_submission_content
        , mine.file_name AS my_submission_file_name
        , mine.marks_hundredths AS my_marks_hundredths
        , mine.feedback AS my_feedback
      ''';
      studentJoin =
          'LEFT JOIN assignment_submissions mine '
          'ON mine.assignment_id = a.id AND mine.student_user_id = ?';
    } else if (viewer.role == 'Teacher') {
      final keys = await _teacherClassKeys(viewer);
      if (keys.isEmpty) return [];
      final clauses = keys
          .map((_) => '(lower(a.grade || "-" || a.section) = ?)')
          .join(' OR ');
      filter = ' AND ($clauses)';
      args.addAll(keys);
    }
    args.insert(viewer.role == 'Student' ? 1 : 0, schoolId);
    return _db.rawQuery('''
      SELECT a.*, u.full_name AS teacher_name,
        (SELECT COUNT(*) FROM assignment_submissions s
          WHERE s.assignment_id = a.id) AS submission_count,
        (SELECT COUNT(*) FROM assignment_submissions s
          WHERE s.assignment_id = a.id AND s.status = 'Graded') AS graded_count
        $studentFields
      FROM assignments a JOIN users u ON u.id = a.created_by
      $studentJoin
      WHERE a.school_id = ?$filter ORDER BY a.id DESC
      ''', args);
  }

  Future<int> createAssignment(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String title,
    required String description,
    required String dueDate,
    int totalMarks = 100,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot create assignments.');
    }
    final parsedDue = DateTime.tryParse(dueDate);
    if (grade.trim().isEmpty ||
        section.trim().isEmpty ||
        subject.trim().isEmpty ||
        title.trim().isEmpty ||
        parsedDue == null ||
        parsedDue.toIso8601String().substring(0, 10) != dueDate) {
      throw ArgumentError('Enter a class, subject, title, and valid due date.');
    }
    if (totalMarks < 1 || totalMarks > 1000) {
      throw ArgumentError('Total marks must be between 1 and 1000.');
    }
    if (actor.role == 'Teacher' &&
        !await _teacherAssignedToClass(actor, grade, section)) {
      throw StateError('This class is not assigned to your teacher account.');
    }
    final id = await _db.insert('assignments', {
      'school_id': schoolId,
      'grade': grade.trim(),
      'section': section.trim(),
      'subject': subject.trim(),
      'title': title.trim(),
      'description': description.trim(),
      'due_date': dueDate,
      'total_marks': totalMarks,
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Created assignment',
      entityType: 'assignment',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  Future<void> deleteAssignment(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    final rows = await _db.query(
      'assignments',
      columns: ['created_by'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Assignment not found.');
    final isOwner = (rows.first['created_by'] as int?) == actor.id;
    if (!isOwner &&
        !const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('You can only delete assignments you created.');
    }
    await _db.delete(
      'assignments',
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
  }

  Future<List<Map<String, Object?>>> submissionsFor(
    LocalUser actor,
    int assignmentId,
  ) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Student',
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot view assignment submissions.');
    }
    final rows = await _db.query(
      'assignments',
      columns: ['created_by'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [assignmentId, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Assignment not found.');
    if (actor.role == 'Student') {
      return _db.rawQuery(
        '''
        SELECT s.*, u.full_name AS student_name, u.username AS student_username
        FROM assignment_submissions s JOIN users u ON u.id = s.student_user_id
        WHERE s.assignment_id = ? AND s.student_user_id = ?
        ''',
        [assignmentId, actor.id],
      );
    }
    if (actor.role == 'Teacher' &&
        (rows.first['created_by'] as int?) != actor.id) {
      throw StateError('You can only view submissions for your assignments.');
    }
    return _db.rawQuery(
      '''
      SELECT s.*, u.full_name AS student_name, u.username AS student_username
      FROM assignment_submissions s JOIN users u ON u.id = s.student_user_id
      WHERE s.assignment_id = ? ORDER BY s.submitted_at DESC, s.id DESC
      ''',
      [assignmentId],
    );
  }

  Future<String> assignmentSubmissionPathFor(
    LocalUser viewer,
    int submissionId,
  ) async {
    final schoolId = _requireSchool(viewer);
    final rows = await _db.rawQuery(
      '''
      SELECT s.student_user_id, s.file_path, a.created_by
      FROM assignment_submissions s
      JOIN assignments a ON a.id = s.assignment_id
      WHERE s.id = ? AND s.school_id = ? AND a.school_id = ?
      ''',
      [submissionId, schoolId, schoolId],
    );
    if (rows.isEmpty || rows.first['file_path'] == null) {
      throw StateError('The submission file is not available.');
    }
    final canAccess = switch (viewer.role) {
      'Student' => rows.first['student_user_id'] == viewer.id,
      'Teacher' => rows.first['created_by'] == viewer.id,
      'IT_Admin' || 'Principal' || 'FA' => true,
      _ => false,
    };
    if (!canAccess) {
      throw StateError(
        'This submission file is not available to your account.',
      );
    }
    final path = p.normalize(p.absolute(rows.first['file_path']! as String));
    final folder = p.normalize(
      p.absolute(p.join(_documentsDirectory, '$schoolId', 'assignments')),
    );
    if (!p.isWithin(folder, path)) {
      throw StateError('The submission file path is invalid.');
    }
    if (!await File(path).exists()) {
      throw StateError('The submission file is missing from this device.');
    }
    return path;
  }

  Future<int> submitAssignment(
    LocalUser actor, {
    required int assignmentId,
    required String content,
    String? fileName,
    Uint8List? bytes,
  }) async {
    if (actor.role != 'Student') {
      throw StateError('Only a student can submit assignments.');
    }
    final schoolId = _requireSchool(actor);
    final assignmentRows = await _db.query(
      'assignments',
      where: 'id = ? AND school_id = ?',
      whereArgs: [assignmentId, schoolId],
      limit: 1,
    );
    if (assignmentRows.isEmpty) throw StateError('Assignment not found.');
    final assignment = assignmentRows.first;
    final profile = await _studentProfileOf(actor);
    if (assignment['grade'] != profile['grade'] ||
        assignment['section'] != profile['section']) {
      throw StateError('This assignment is not for your class.');
    }
    if (content.trim().isEmpty && (bytes == null || bytes.isEmpty)) {
      throw ArgumentError('Add a response or attach a file.');
    }
    final upload = await _persistUpload(
      schoolId,
      bytes,
      fileName,
      'assignments',
    );
    final existing = await _db.query(
      'assignment_submissions',
      columns: ['id', 'status', 'file_name', 'file_path'],
      where: 'assignment_id = ? AND student_user_id = ?',
      whereArgs: [assignmentId, actor.id],
      limit: 1,
    );
    if (existing.isNotEmpty && existing.first['status'] == 'Graded') {
      throw StateError('This submission has already been graded.');
    }
    if (existing.isEmpty) {
      return _db.insert('assignment_submissions', {
        'school_id': schoolId,
        'assignment_id': assignmentId,
        'student_user_id': actor.id,
        'content': content.trim(),
        'file_name': upload?.name ?? existing.first['file_name'],
        'file_path': upload?.path ?? existing.first['file_path'],
        'status': 'Submitted',
      });
    }
    await _db.update(
      'assignment_submissions',
      {
        'content': content.trim(),
        'file_name': upload?.name,
        'file_path': upload?.path,
        'status': 'Submitted',
        'submitted_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [existing.first['id']],
    );
    return existing.first['id']! as int;
  }

  Future<void> gradeSubmission(
    LocalUser actor, {
    required int submissionId,
    required int marksHundredths,
    required String feedback,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot grade submissions.');
    }
    final rows = await _db.rawQuery(
      '''
      SELECT s.id, a.created_by, a.total_marks
      FROM assignment_submissions s
      JOIN assignments a ON a.id = s.assignment_id
      WHERE s.id = ? AND s.school_id = ?
      ''',
      [submissionId, schoolId],
    );
    if (rows.isEmpty) throw StateError('Submission not found.');
    if (actor.role == 'Teacher' &&
        (rows.first['created_by'] as int?) != actor.id) {
      throw StateError('You can only grade submissions for your assignments.');
    }
    final total = ((rows.first['total_marks'] as int?) ?? 100) * 100;
    if (marksHundredths < 0 || marksHundredths > total) {
      throw ArgumentError('Marks must be between 0 and the assignment total.');
    }
    await _db.update(
      'assignment_submissions',
      {
        'status': 'Graded',
        'marks_hundredths': marksHundredths,
        'feedback': feedback.trim(),
        'graded_by': actor.id,
        'graded_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [submissionId],
    );
  }

  Future<List<Map<String, Object?>>> homeworkFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    if (!const {
      'Student',
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(viewer.role)) {
      throw StateError('Your role cannot view homework.');
    }
    final args = <Object?>[];
    var filter = '';
    var studentFields = '';
    var studentJoin = '';
    if (viewer.role == 'Student') {
      final profile = await _studentProfileOf(viewer);
      args.add(viewer.id);
      filter = ' AND h.grade = ? AND h.section = ?';
      args.add(profile['grade']);
      args.add(profile['section']);
      studentFields = '''
        , mine.id AS my_submission_id
        , mine.status AS my_submission_status
        , mine.content AS my_submission_content
        , mine.file_name AS my_submission_file_name
        , mine.submitted_at AS my_submitted_at
      ''';
      studentJoin =
          'LEFT JOIN homework_submissions mine '
          'ON mine.homework_id = h.id AND mine.student_user_id = ?';
    } else if (viewer.role == 'Teacher') {
      final keys = await _teacherClassKeys(viewer);
      if (keys.isEmpty) return [];
      final clauses = keys
          .map((_) => '(lower(h.grade || "-" || h.section) = ?)')
          .join(' OR ');
      filter = ' AND ($clauses)';
      args.addAll(keys);
    }
    args.insert(viewer.role == 'Student' ? 1 : 0, schoolId);
    return _db.rawQuery('''
      SELECT h.*, u.full_name AS teacher_name,
        (SELECT COUNT(*) FROM homework_submissions s
          WHERE s.homework_id = h.id) AS submission_count
        $studentFields
      FROM homework h JOIN users u ON u.id = h.created_by
      $studentJoin
      WHERE h.school_id = ?$filter ORDER BY h.id DESC
      ''', args);
  }

  Future<int> createHomework(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String title,
    required String description,
    required String dueDate,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot create homework.');
    }
    final parsedDue = DateTime.tryParse(dueDate);
    if (grade.trim().isEmpty ||
        section.trim().isEmpty ||
        subject.trim().isEmpty ||
        title.trim().isEmpty ||
        parsedDue == null ||
        parsedDue.toIso8601String().substring(0, 10) != dueDate) {
      throw ArgumentError('Enter a class, subject, title, and valid due date.');
    }
    if (actor.role == 'Teacher' &&
        !await _teacherAssignedToClass(actor, grade, section)) {
      throw StateError('This class is not assigned to your teacher account.');
    }
    final id = await _db.insert('homework', {
      'school_id': schoolId,
      'grade': grade.trim(),
      'section': section.trim(),
      'subject': subject.trim(),
      'title': title.trim(),
      'description': description.trim(),
      'due_date': dueDate,
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Created homework',
      entityType: 'homework',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  Future<void> deleteHomework(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    final rows = await _db.query(
      'homework',
      columns: ['created_by'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Homework not found.');
    final isOwner = (rows.first['created_by'] as int?) == actor.id;
    if (!isOwner &&
        !const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('You can only delete homework you created.');
    }
    await _db.delete(
      'homework',
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
  }

  Future<List<Map<String, Object?>>> homeworkSubmissionsFor(
    LocalUser actor,
    int homeworkId,
  ) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Student',
      'Teacher',
      'IT_Admin',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot view homework submissions.');
    }
    final homework = await _db.query(
      'homework',
      columns: ['created_by'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [homeworkId, schoolId],
      limit: 1,
    );
    if (homework.isEmpty) throw StateError('Homework not found.');
    if (actor.role == 'Student') {
      return _db.query(
        'homework_submissions',
        where: 'homework_id = ? AND school_id = ? AND student_user_id = ?',
        whereArgs: [homeworkId, schoolId, actor.id],
        orderBy: 'submitted_at DESC',
        limit: 1,
      );
    }
    if (actor.role == 'Teacher' && homework.first['created_by'] != actor.id) {
      throw StateError('You can only review homework you created.');
    }
    return _db.rawQuery(
      '''
      SELECT s.*, u.full_name AS student_name, u.username AS student_username
      FROM homework_submissions s JOIN users u ON u.id = s.student_user_id
      WHERE s.homework_id = ? AND s.school_id = ?
      ORDER BY s.submitted_at DESC, s.id DESC
      ''',
      [homeworkId, schoolId],
    );
  }

  Future<String> homeworkSubmissionPathFor(
    LocalUser viewer,
    int submissionId,
  ) async {
    final schoolId = _requireSchool(viewer);
    final rows = await _db.rawQuery(
      '''
      SELECT s.student_user_id, s.file_path, h.created_by
      FROM homework_submissions s
      JOIN homework h ON h.id = s.homework_id
      WHERE s.id = ? AND s.school_id = ? AND h.school_id = ?
      ''',
      [submissionId, schoolId, schoolId],
    );
    if (rows.isEmpty || rows.first['file_path'] == null) {
      throw StateError('The homework file is not available.');
    }
    final canAccess = switch (viewer.role) {
      'Student' => rows.first['student_user_id'] == viewer.id,
      'Teacher' => rows.first['created_by'] == viewer.id,
      'IT_Admin' || 'Principal' || 'FA' => true,
      _ => false,
    };
    if (!canAccess) {
      throw StateError('This homework file is not available to your account.');
    }
    final path = p.normalize(p.absolute(rows.first['file_path']! as String));
    final folder = p.normalize(
      p.absolute(p.join(_documentsDirectory, '$schoolId', 'homework')),
    );
    if (!p.isWithin(folder, path)) {
      throw StateError('The homework file path is invalid.');
    }
    if (!await File(path).exists()) {
      throw StateError('The homework file is missing from this device.');
    }
    return path;
  }

  Future<void> submitHomework(
    LocalUser actor, {
    required int homeworkId,
    required String content,
    String? fileName,
    Uint8List? bytes,
  }) async {
    if (actor.role != 'Student') {
      throw StateError('Only a student can submit homework.');
    }
    final schoolId = _requireSchool(actor);
    final rows = await _db.query(
      'homework',
      where: 'id = ? AND school_id = ?',
      whereArgs: [homeworkId, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Homework not found.');
    final profile = await _studentProfileOf(actor);
    if (rows.first['grade'] != profile['grade'] ||
        rows.first['section'] != profile['section']) {
      throw StateError('This homework is not for your class.');
    }
    final existing = await _db.query(
      'homework_submissions',
      columns: ['file_name', 'file_path'],
      where: 'homework_id = ? AND school_id = ? AND student_user_id = ?',
      whereArgs: [homeworkId, schoolId, actor.id],
      limit: 1,
    );
    if (content.trim().isEmpty &&
        (bytes == null || bytes.isEmpty) &&
        (existing.isEmpty || existing.first['file_path'] == null)) {
      throw ArgumentError('Add your homework answer or attach a file.');
    }
    final upload = await _persistUpload(schoolId, bytes, fileName, 'homework');
    final oldFileName = existing.isEmpty ? null : existing.first['file_name'];
    final oldFilePath = existing.isEmpty ? null : existing.first['file_path'];
    await _db.insert('homework_submissions', {
      'school_id': schoolId,
      'homework_id': homeworkId,
      'student_user_id': actor.id,
      'content': content.trim(),
      'file_name': upload?.name ?? oldFileName,
      'file_path': upload?.path ?? oldFilePath,
      'status': 'Submitted',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ===========================================================================
  // LEAVE WORKFLOW
  // ===========================================================================

  Future<List<Map<String, Object?>>> leaveRequestsFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student' || viewer.role == 'Teacher') {
      filter = ' AND l.requester_user_id = ?';
      args.add(viewer.id);
    } else if (viewer.role == 'Finance') {
      filter = " AND l.requester_role = 'Teacher'";
    }
    return _db.rawQuery('''
      SELECT l.*, u.full_name AS requester_name, u.username AS requester_username,
        r.full_name AS reviewed_by_name
      FROM leave_requests l
      JOIN users u ON u.id = l.requester_user_id
      LEFT JOIN users r ON r.id = l.reviewed_by
      WHERE l.school_id = ?$filter ORDER BY l.id DESC
      ''', args);
  }

  Future<List<Map<String, Object?>>> studentLeaveRequestsFor(
    LocalUser viewer,
  ) async {
    if (viewer.role != 'Teacher') {
      throw StateError('Only teachers can view student leave requests.');
    }
    final schoolId = _requireSchool(viewer);
    final requests = await _db.rawQuery(
      '''
      SELECT l.*, u.full_name AS requester_name, u.username AS requester_username,
        r.full_name AS reviewed_by_name, p.grade, p.section
      FROM leave_requests l
      JOIN users u ON u.id = l.requester_user_id
      JOIN student_profiles p
        ON p.user_id = u.id AND p.school_id = l.school_id
      LEFT JOIN users r ON r.id = l.reviewed_by
      WHERE l.school_id = ? AND l.requester_role = 'Student'
        AND l.status = 'Approved'
      ORDER BY l.id DESC
      ''',
      [schoolId],
    );
    if (requests.isEmpty) return requests;
    final schedules = await _db.rawQuery(
      '''
      SELECT DISTINCT t.grade, t.section, t.day
      FROM timetable_entries t
      JOIN course_assignments c
        ON c.school_id = t.school_id AND c.grade = t.grade
        AND c.section = t.section AND c.subject = t.subject
        AND c.teacher_user_id = t.teacher_user_id
      WHERE t.school_id = ? AND t.teacher_user_id = ? AND t.period = 1
      ''',
      [schoolId, viewer.id],
    );
    final daysByClass = <String, Set<String>>{};
    for (final schedule in schedules) {
      final classKey = '${schedule['grade']}-${schedule['section']}';
      daysByClass.putIfAbsent(classKey, () => <String>{}).add(
        schedule['day']! as String,
      );
    }
    return requests.where((request) {
      final grade = request['grade'] as String? ?? '';
      final section = request['section'] as String? ?? '';
      final scheduledDays = daysByClass['$grade-$section'];
      if (scheduledDays == null || scheduledDays.isEmpty) return false;
      final start = DateTime.tryParse(request['start_date']! as String);
      final end = DateTime.tryParse(request['end_date']! as String);
      if (start == null || end == null) return false;
      for (
        var date = start;
        !date.isAfter(end);
        date = date.add(const Duration(days: 1))
      ) {
        final day = _weekdayFor(date.toIso8601String().substring(0, 10));
        if (day != null && scheduledDays.contains(day)) return true;
      }
      return false;
    }).toList();
  }

  Future<int> createLeaveRequest(
    LocalUser actor, {
    required String leaveType,
    required String startDate,
    required String endDate,
    required String reason,
    String? attachmentName,
    String? attachmentPath,
  }) async {
    final schoolId = _requireSchool(actor);
    if (actor.role != 'Student' && actor.role != 'Teacher') {
      throw StateError('Only students and teachers can request leave.');
    }
    final start = DateTime.tryParse(startDate);
    final end = DateTime.tryParse(endDate);
    if (start == null ||
        end == null ||
        start.toIso8601String().substring(0, 10) != startDate ||
        end.toIso8601String().substring(0, 10) != endDate ||
        end.isBefore(start)) {
      throw ArgumentError('Enter a valid start and end date.');
    }
    if (reason.trim().isEmpty) throw ArgumentError('Explain the leave reason.');
    final id = await _db.insert('leave_requests', {
      'school_id': schoolId,
      'requester_user_id': actor.id,
      'requester_role': actor.role,
      'leave_type': leaveType.trim().isEmpty ? 'Personal' : leaveType.trim(),
      'start_date': startDate,
      'end_date': endDate,
      'reason': reason.trim(),
      'attachment_name': attachmentName,
      'attachment_path': attachmentPath,
      'status': 'Pending',
    });
    await _logActivity(
      actor,
      'Requested leave',
      entityType: 'leave_request',
      entityId: id,
      details: '$startDate → $endDate',
    );
    return id;
  }

  Future<void> reviewLeaveRequest(
    LocalUser actor,
    int id, {
    required String status,
    String note = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'FA', 'Principal', 'Finance'}.contains(actor.role) ||
        !const {'Approved', 'Rejected'}.contains(status)) {
      throw StateError('Your role cannot review leave requests.');
    }
    final rows = await _db.query(
      'leave_requests',
      columns: ['requester_role', 'status'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Leave request not found.');
    if (rows.first['status'] != 'Pending') {
      throw StateError('This leave request has already been reviewed.');
    }
    if (actor.role == 'Finance' && rows.first['requester_role'] != 'Teacher') {
      throw StateError('Finance can review teacher leave only.');
    }
    await _db.update(
      'leave_requests',
      {'status': status, 'reviewed_by': actor.id, 'review_note': note.trim()},
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    await _logActivity(
      actor,
      'Reviewed leave ($status)',
      entityType: 'leave_request',
      entityId: id,
      details: note.trim(),
    );
  }

  Future<void> cancelLeaveRequest(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    final changed = await _db.update(
      'leave_requests',
      {'status': 'Cancelled'},
      where:
          'id = ? AND school_id = ? AND requester_user_id = ? AND status = ?',
      whereArgs: [id, schoolId, actor.id, 'Pending'],
    );
    if (changed != 1) {
      throw StateError('Only your pending leave request can be cancelled.');
    }
  }

  // ===========================================================================
  // LIBRARY
  // ===========================================================================

  Future<List<Map<String, Object?>>> libraryBooksFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    return _db.query(
      'library_books',
      where: 'school_id = ?',
      whereArgs: [schoolId],
      orderBy: 'title COLLATE NOCASE',
    );
  }

  Future<int> addLibraryBook(
    LocalUser actor, {
    required String title,
    String author = '',
    String isbn = '',
    String category = 'General',
    String shelf = '',
    int copies = 1,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot add library books.');
    }
    if (title.trim().isEmpty) throw ArgumentError('Enter the book title.');
    if (copies < 1 || copies > 500) {
      throw ArgumentError('Copies must be between 1 and 500.');
    }
    final id = await _db.insert('library_books', {
      'school_id': schoolId,
      'title': title.trim(),
      'author': author.trim(),
      'isbn': isbn.trim(),
      'category': category.trim().isEmpty ? 'General' : category.trim(),
      'shelf': shelf.trim(),
      'total_copies': copies,
      'available_copies': copies,
    });
    await _logActivity(
      actor,
      'Added library book',
      entityType: 'library_book',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  Future<int> issueBook(
    LocalUser actor, {
    required int bookId,
    required int borrowerUserId,
    required String dueDate,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot issue library books.');
    }
    final due = DateTime.tryParse(dueDate);
    if (due == null || due.toIso8601String().substring(0, 10) != dueDate) {
      throw ArgumentError('Enter a valid due date.');
    }
    final borrower = await _db.query(
      'users',
      columns: ['id'],
      where: 'id = ? AND school_id = ? AND active = 1',
      whereArgs: [borrowerUserId, schoolId],
      limit: 1,
    );
    if (borrower.isEmpty) {
      throw ArgumentError('The borrower is not an active user in this school.');
    }
    return _db.transaction((txn) async {
      final books = await txn.query(
        'library_books',
        columns: ['id'],
        where: 'id = ? AND school_id = ?',
        whereArgs: [bookId, schoolId],
        limit: 1,
      );
      if (books.isEmpty) throw StateError('Book not found.');
      final reserved = await txn.rawUpdate(
        '''
        UPDATE library_books
        SET available_copies = available_copies - 1
        WHERE id = ? AND school_id = ? AND available_copies > 0
        ''',
        [bookId, schoolId],
      );
      if (reserved != 1) {
        throw StateError('No copies of this book are available.');
      }
      final issueId = await txn.insert('library_issues', {
        'school_id': schoolId,
        'book_id': bookId,
        'borrower_user_id': borrowerUserId,
        'issued_date': _today(),
        'due_date': dueDate,
        'status': 'Issued',
        'issued_by': actor.id,
      });
      return issueId;
    });
  }

  Future<void> returnBook(
    LocalUser actor,
    int issueId, {
    int fineMinor = 0,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot process returns.');
    }
    if (fineMinor < 0) throw ArgumentError('Fine cannot be negative.');
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'library_issues',
        columns: ['book_id', 'status'],
        where: 'id = ? AND school_id = ?',
        whereArgs: [issueId, schoolId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Loan record not found.');
      if (rows.first['status'] == 'Returned') {
        throw StateError('This book was already returned.');
      }
      final returned = await txn.update(
        'library_issues',
        {
          'status': 'Returned',
          'returned_date': _today(),
          'fine_minor': fineMinor,
          'returned_by': actor.id,
        },
        where: 'id = ? AND school_id = ? AND status = ?',
        whereArgs: [issueId, schoolId, 'Issued'],
      );
      if (returned != 1) throw StateError('This book was already returned.');
      await txn.rawUpdate(
        '''
        UPDATE library_books
        SET available_copies = MIN(total_copies, available_copies + 1)
        WHERE id = ? AND school_id = ?
        ''',
        [rows.first['book_id'], schoolId],
      );
    });
  }

  Future<List<Map<String, Object?>>> libraryIssuesFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[_today(), schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      filter = ' AND i.borrower_user_id = ?';
      args.add(viewer.id);
    }
    return _db.rawQuery('''
      SELECT i.*, b.title AS book_title, b.author AS book_author,
        u.full_name AS borrower_name, u.username AS borrower_username,
        CASE WHEN i.status = 'Issued' AND i.due_date < ? THEN 1 ELSE 0 END
          AS is_overdue
      FROM library_issues i
      JOIN library_books b ON b.id = i.book_id
      JOIN users u ON u.id = i.borrower_user_id
      WHERE i.school_id = ?$filter ORDER BY i.id DESC
      ''', args);
  }

  // ===========================================================================
  // PAYROLL
  // ===========================================================================

  Future<List<Map<String, Object?>>> payrollProfilesFor(LocalUser actor) async {
    final schoolId = _requireSchool(actor);
    if (actor.role == 'Teacher') {
      return _db.rawQuery(
        '''
        SELECT p.*, u.full_name AS teacher_name
        FROM teacher_payroll_profiles p JOIN users u ON u.id = p.teacher_user_id
        WHERE p.school_id = ? AND p.teacher_user_id = ?
        ''',
        [schoolId, actor.id],
      );
    }

    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot view payroll profiles.');
    }
    return _db.rawQuery(
      '''
      SELECT p.*, u.full_name AS teacher_name
      FROM teacher_payroll_profiles p JOIN users u ON u.id = p.teacher_user_id
      WHERE p.school_id = ? ORDER BY u.full_name
      ''',
      [schoolId],
    );
  }

  Future<Map<String, Object?>> schoolLeavePolicyFor(LocalUser actor) async {
    if (actor.role != 'IT_Admin') {
      throw StateError('Only the IT Admin can view leave policy settings.');
    }
    final schoolId = _requireSchool(actor);
    final rows = await _db.query(
      'school_leave_policies',
      where: 'school_id = ?',
      whereArgs: [schoolId],
      limit: 1,
    );
    return rows.isEmpty
        ? {
            'school_id': schoolId,
            'student_fa_threshold_days': 2,
            'permanent_teacher_annual_days': 20,
            'contract_teacher_annual_days': 10,
          }
        : rows.first;
  }

  Future<void> saveSchoolLeavePolicy(
    LocalUser actor, {
    required int studentFaThresholdDays,
    required int permanentTeacherAnnualDays,
    required int contractTeacherAnnualDays,
  }) async {
    if (actor.role != 'IT_Admin') {
      throw StateError('Only the IT Admin can update leave policy settings.');
    }
    final schoolId = _requireSchool(actor);
    final values = [
      studentFaThresholdDays,
      permanentTeacherAnnualDays,
      contractTeacherAnnualDays,
    ];
    if (values.any((days) => days < 0 || days > 366)) {
      throw ArgumentError('Leave thresholds must be between 0 and 366 days.');
    }
    await _db.transaction((txn) async {
      await txn.insert(
        'school_leave_policies',
        {
          'school_id': schoolId,
          'student_fa_threshold_days': studentFaThresholdDays,
          'permanent_teacher_annual_days': permanentTeacherAnnualDays,
          'contract_teacher_annual_days': contractTeacherAnnualDays,
          'updated_by': actor.id,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.rawUpdate(
        '''
        UPDATE teacher_payroll_profiles
        SET annual_leave_days = CASE employment_type
          WHEN 'Contract' THEN ? ELSE ? END,
          updated_by = ?
        WHERE school_id = ?
        ''',
        [
          contractTeacherAnnualDays,
          permanentTeacherAnnualDays,
          actor.id,
          schoolId,
        ],
      );
      await txn.insert('activity_log', {
        'school_id': schoolId,
        'user_id': actor.id,
        'action': 'Leave policy updated',
        'entity_type': 'leave_policy',
        'details':
            'Student FA threshold: $studentFaThresholdDays; permanent teacher: $permanentTeacherAnnualDays; contract teacher: $contractTeacherAnnualDays.',
      });
    });
  }

  Future<void> setPayrollProfile(
    LocalUser actor, {
    required int teacherUserId,
    required int baseMinor,
    required int allowancesMinor,
    required int deductionsMinor,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot update payroll profiles.');
    }
    if (baseMinor < 0 || allowancesMinor < 0 || deductionsMinor < 0) {
      throw ArgumentError('Payroll amounts cannot be negative.');
    }
    final teacher = await _db.query(
      'users',
      columns: ['id'],
      where: "id = ? AND school_id = ? AND role = 'Teacher' AND active = 1",
      whereArgs: [teacherUserId, schoolId],
      limit: 1,
    );
    if (teacher.isEmpty) {
      throw ArgumentError('Select an active teacher in this school.');
    }
    final existing = await _db.query(
      'teacher_payroll_profiles',
      columns: ['teacher_user_id'],
      where: 'teacher_user_id = ?',
      whereArgs: [teacherUserId],
      limit: 1,
    );
    final values = {
      'school_id': schoolId,
      'base_salary_minor': baseMinor,
      'allowances_minor': allowancesMinor,
      'deductions_minor': deductionsMinor,
      'updated_by': actor.id,
    };
    if (existing.isEmpty) {
      await _db.insert('teacher_payroll_profiles', {
        'teacher_user_id': teacherUserId,
        ...values,
      });
    } else {
      await _db.update(
        'teacher_payroll_profiles',
        values,
        where: 'teacher_user_id = ?',
        whereArgs: [teacherUserId],
      );
    }
    await _logActivity(
      actor,
      'Updated payroll profile',
      entityType: 'payroll_profile',
      entityId: teacherUserId,
    );
  }

  Future<List<Map<String, Object?>>> payrollRunsFor(LocalUser actor) async {
    final schoolId = _requireSchool(actor);
    if (actor.role == 'Teacher') {
      return _db.rawQuery(
        '''
        SELECT DISTINCT r.* FROM payroll_runs r
        JOIN payroll_items i ON i.run_id = r.id
        WHERE r.school_id = ? AND i.teacher_user_id = ?
        ORDER BY r.month DESC
        ''',
        [schoolId, actor.id],
      );
    }
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot view payroll runs.');
    }
    return _db.query(
      'payroll_runs',
      where: 'school_id = ?',
      whereArgs: [schoolId],
      orderBy: 'month DESC',
    );
  }

  Future<int> runPayroll(LocalUser actor, {required String month}) async {
    final schoolId = _requireSchool(actor);
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot run payroll.');
    }
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) {
      throw ArgumentError('Use a month in YYYY-MM format.');
    }
    final existing = await _db.query(
      'payroll_runs',
      columns: ['id'],
      where: 'school_id = ? AND month = ?',
      whereArgs: [schoolId, month],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw StateError('Payroll for $month already exists.');
    }
    final teachers = await _db.rawQuery(
      '''
      SELECT u.id, COALESCE(p.base_salary_minor, 0) AS base_minor,
        COALESCE(p.allowances_minor, 0) AS allowances_minor,
        COALESCE(p.deductions_minor, 0) AS deductions_minor
      FROM users u
      LEFT JOIN teacher_payroll_profiles p ON p.teacher_user_id = u.id
      WHERE u.school_id = ? AND u.role = 'Teacher' AND u.active = 1
      ORDER BY u.full_name
      ''',
      [schoolId],
    );
    if (teachers.isEmpty) {
      throw StateError('There are no active teachers to pay.');
    }
    return _db.transaction((txn) async {
      final runId = await txn.insert('payroll_runs', {
        'school_id': schoolId,
        'month': month,
        'status': 'Draft',
        'created_by': actor.id,
      });
      for (final teacher in teachers) {
        final base = teacher['base_minor']! as int;
        final allowances = teacher['allowances_minor']! as int;
        final deductions = teacher['deductions_minor']! as int;
        final net = (base + allowances - deductions).clamp(0, 1 << 62);
        await txn.insert('payroll_items', {
          'school_id': schoolId,
          'run_id': runId,
          'teacher_user_id': teacher['id'],
          'base_minor': base,
          'allowances_minor': allowances,
          'deductions_minor': deductions,
          'net_minor': net,
          'status': 'Pending',
        });
      }
      return runId;
    });
  }

  Future<List<Map<String, Object?>>> payrollItemsFor(
    LocalUser actor,
    int runId,
  ) async {
    final schoolId = _requireSchool(actor);
    final runs = await _db.query(
      'payroll_runs',
      columns: ['id'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [runId, schoolId],
      limit: 1,
    );
    if (runs.isEmpty) throw StateError('Payroll run not found.');
    final args = <Object?>[runId];
    var filter = '';
    if (actor.role == 'Teacher') {
      filter = ' AND i.teacher_user_id = ?';
      args.add(actor.id);
    } else if (!const {
      'Finance',
      'IT_Admin',
      'Principal',
    }.contains(actor.role)) {
      throw StateError('Your role cannot view payroll items.');
    }
    return _db.rawQuery('''
      SELECT i.*, u.full_name AS teacher_name, u.username AS teacher_username
      FROM payroll_items i JOIN users u ON u.id = i.teacher_user_id
      WHERE i.run_id = ?$filter ORDER BY u.full_name
      ''', args);
  }

  Future<void> markPayrollPaid(LocalUser actor, int itemId) async {
    final schoolId = _requireSchool(actor);
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot release payroll.');
    }
    final rows = await _db.query(
      'payroll_items',
      columns: ['run_id', 'status'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [itemId, schoolId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Payroll item not found.');
    final runId = rows.first['run_id']! as int;
    await _db.update(
      'payroll_items',
      {'status': 'Paid', 'paid_at': DateTime.now().toIso8601String()},
      where: 'id = ? AND school_id = ?',
      whereArgs: [itemId, schoolId],
    );
    final pending = Sqflite.firstIntValue(
      await _db.rawQuery(
        "SELECT COUNT(*) FROM payroll_items WHERE run_id = ? AND status != 'Paid'",
        [runId],
      ),
    );
    if ((pending ?? 0) == 0) {
      await _db.update(
        'payroll_runs',
        {'status': 'Paid'},
        where: 'id = ? AND school_id = ?',
        whereArgs: [runId, schoolId],
      );
    }
  }

  // ===========================================================================
  // CERTIFICATES & CONDUCT
  // ===========================================================================

  Future<List<Map<String, Object?>>> certificatesFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      filter = ' AND c.student_user_id = ?';
      args.add(viewer.id);
    }
    return _db.rawQuery('''
      SELECT c.*, u.full_name AS student_name, u.username AS student_username,
        p.grade, p.section, i.full_name AS issued_by_name
      FROM student_certificates c
      JOIN users u ON u.id = c.student_user_id
      LEFT JOIN student_profiles p ON p.user_id = c.student_user_id
      LEFT JOIN users i ON i.id = c.issued_by
      WHERE c.school_id = ?$filter ORDER BY c.id DESC
      ''', args);
  }

  Future<int> issueCertificate(
    LocalUser actor, {
    required int studentUserId,
    required String certificateType,
    String note = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'IT_Admin',
      'GR_Office',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot issue certificates.');
    }
    if (certificateType.trim().isEmpty) {
      throw ArgumentError('Choose a certificate type.');
    }
    final student = await _db.query(
      'users',
      columns: ['id'],
      where: "id = ? AND school_id = ? AND role = 'Student' AND active = 1",
      whereArgs: [studentUserId, schoolId],
      limit: 1,
    );
    if (student.isEmpty) {
      throw ArgumentError('Select an active student in this school.');
    }
    final letters = certificateType.trim().toUpperCase().replaceAll(
      RegExp(r'[^A-Z]'),
      '',
    );
    final prefix = letters.padRight(3, 'X').substring(0, 3);
    final serial = '$prefix-${DateTime.now().millisecondsSinceEpoch}';
    final id = await _db.insert('student_certificates', {
      'school_id': schoolId,
      'student_user_id': studentUserId,
      'certificate_type': certificateType.trim(),
      'serial_no': serial,
      'issued_date': _today(),
      'issued_by': actor.id,
      'status': 'Issued',
      'note': note.trim(),
    });
    await _logActivity(
      actor,
      'Issued certificate',
      entityType: 'certificate',
      entityId: id,
      details: '$certificateType · $serial',
    );
    return id;
  }

  Future<void> markCertificateCollected(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'IT_Admin',
      'GR_Office',
      'Principal',
      'FA',
    }.contains(actor.role)) {
      throw StateError('Your role cannot update certificates.');
    }
    final changed = await _db.update(
      'student_certificates',
      {'status': 'Collected'},
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    if (changed != 1) throw StateError('Certificate not found.');
  }

  Future<Map<String, Object?>?> verifyCertificate(String serial) async {
    final rows = await _db.rawQuery(
      '''
      SELECT c.serial_no, c.certificate_type, c.issued_date, c.status,
        u.full_name AS student_name, p.grade, p.section, s.name AS school_name
      FROM student_certificates c
      JOIN users u ON u.id = c.student_user_id
      LEFT JOIN student_profiles p ON p.user_id = c.student_user_id
      JOIN schools s ON s.id = c.school_id
      WHERE c.serial_no = ?
      LIMIT 1
      ''',
      [serial.trim()],
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> conductLogsFor(
    LocalUser viewer, {
    int? studentUserId,
  }) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      filter = ' AND c.student_user_id = ?';
      args.add(viewer.id);
    } else if (studentUserId != null) {
      filter = ' AND c.student_user_id = ?';
      args.add(studentUserId);
    }
    return _db.rawQuery('''
      SELECT c.*, u.full_name AS student_name, r.full_name AS recorded_by_name
      FROM student_conduct_logs c
      JOIN users u ON u.id = c.student_user_id
      JOIN users r ON r.id = c.recorded_by
      WHERE c.school_id = ?$filter ORDER BY c.id DESC
      ''', args);
  }

  Future<int> addConductLog(
    LocalUser actor, {
    required int studentUserId,
    required String entryType,
    required String title,
    String details = '',
    String severity = 'Low',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'FA',
      'Principal',
      'IT_Admin',
    }.contains(actor.role)) {
      throw StateError('Your role cannot record conduct entries.');
    }
    if (!const {'Commendation', 'Warning', 'Incident'}.contains(entryType)) {
      throw ArgumentError('Choose a valid conduct type.');
    }
    if (!const {'Low', 'Medium', 'High'}.contains(severity)) {
      throw ArgumentError('Choose a valid severity.');
    }
    if (title.trim().isEmpty) throw ArgumentError('Enter a conduct title.');
    final student = await _db.query(
      'users',
      columns: ['id'],
      where: "id = ? AND school_id = ? AND role = 'Student'",
      whereArgs: [studentUserId, schoolId],
      limit: 1,
    );
    if (student.isEmpty)
      throw ArgumentError('Select a student in this school.');
    final id = await _db.insert('student_conduct_logs', {
      'school_id': schoolId,
      'student_user_id': studentUserId,
      'entry_type': entryType,
      'title': title.trim(),
      'details': details.trim(),
      'severity': severity,
      'recorded_by': actor.id,
    });
    await _logActivity(
      actor,
      'Recorded conduct entry',
      entityType: 'conduct',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  // ===========================================================================
  // DOCUMENT VERIFICATION, BOARD RESULTS & PARENT COMMUNICATION
  // ===========================================================================

  Future<List<Map<String, Object?>>> documentVerificationsFor(
    LocalUser viewer,
  ) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      filter = ' AND v.student_user_id = ?';
      args.add(viewer.id);
    }
    return _db.rawQuery('''
      SELECT v.*, u.full_name AS student_name, p.grade, p.section,
        r.full_name AS verified_by_name
      FROM document_verification v
      JOIN users u ON u.id = v.student_user_id
      LEFT JOIN student_profiles p ON p.user_id = v.student_user_id
      LEFT JOIN users r ON r.id = v.verified_by
      WHERE v.school_id = ?$filter ORDER BY v.id DESC
      ''', args);
  }

  Future<int> createDocumentVerification(
    LocalUser actor, {
    required int studentUserId,
    required String documentType,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'GR_Office', 'IT_Admin'}.contains(actor.role)) {
      throw StateError('Only the GR Office can register documents.');
    }
    if (documentType.trim().isEmpty) {
      throw ArgumentError('Choose a document type.');
    }
    final student = await _db.query(
      'users',
      columns: ['id'],
      where: "id = ? AND school_id = ? AND role = 'Student'",
      whereArgs: [studentUserId, schoolId],
      limit: 1,
    );
    if (student.isEmpty)
      throw ArgumentError('Select a student in this school.');
    return _db.insert('document_verification', {
      'school_id': schoolId,
      'student_user_id': studentUserId,
      'document_type': documentType.trim(),
      'status': 'Pending',
    });
  }

  Future<void> reviewDocumentVerification(
    LocalUser actor, {
    required int id,
    required String status,
    String note = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'GR_Office', 'IT_Admin'}.contains(actor.role)) {
      throw StateError('Only the GR Office can review documents.');
    }
    if (!const {'Verified', 'Rejected'}.contains(status)) {
      throw ArgumentError('Choose Verified or Rejected.');
    }
    final changed = await _db.update(
      'document_verification',
      {
        'status': status,
        'note': note.trim(),
        'verified_by': actor.id,
        'verified_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    if (changed != 1) throw StateError('Document record not found.');
  }

  Future<List<Map<String, Object?>>> boardBatchesFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      final profile = await _studentProfileOf(viewer);
      filter = " AND b.published = 1 AND (b.grade = ? OR b.grade = '')";
      args.add(profile['grade']);
    }
    return _db.rawQuery('''
      SELECT b.*, u.full_name AS created_by_name,
        (SELECT COUNT(*) FROM board_result_entries e WHERE e.batch_id = b.id)
          AS entry_count
      FROM board_result_batches b LEFT JOIN users u ON u.id = b.created_by
      WHERE b.school_id = ?$filter ORDER BY b.id DESC
      ''', args);
  }

  Future<int> createBoardBatch(
    LocalUser actor, {
    required String batchName,
    String examType = 'Final-Term',
    String grade = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot create board batches.');
    }
    if (batchName.trim().isEmpty) throw ArgumentError('Enter a batch name.');
    final id = await _db.insert('board_result_batches', {
      'school_id': schoolId,
      'batch_name': batchName.trim(),
      'exam_type': examType.trim().isEmpty ? 'Final-Term' : examType.trim(),
      'grade': grade.trim(),
      'published': 0,
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Created board batch',
      entityType: 'board_batch',
      entityId: id,
      details: batchName.trim(),
    );
    return id;
  }

  Future<List<Map<String, Object?>>> boardEntriesFor(
    LocalUser actor,
    int batchId,
  ) async {
    final schoolId = _requireSchool(actor);
    final batches = await _db.query(
      'board_result_batches',
      columns: ['published'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [batchId, schoolId],
      limit: 1,
    );
    if (batches.isEmpty) throw StateError('Board batch not found.');
    final args = <Object?>[batchId];
    var filter = '';
    if (actor.role == 'Student') {
      if (batches.first['published'] != 1) {
        throw StateError('These results have not been published yet.');
      }
      filter = ' AND e.student_user_id = ?';
      args.add(actor.id);
    }
    return _db.rawQuery('''
      SELECT e.*, u.full_name AS student_name, u.username AS student_username
      FROM board_result_entries e JOIN users u ON u.id = e.student_user_id
      WHERE e.batch_id = ?$filter ORDER BY u.full_name, e.subject
      ''', args);
  }

  Future<void> saveBoardEntry(
    LocalUser actor, {
    required int batchId,
    required int studentUserId,
    required String subject,
    required int marksHundredths,
    required int totalHundredths,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal', 'FA'}.contains(actor.role)) {
      throw StateError('Your role cannot enter board results.');
    }
    if (subject.trim().isEmpty ||
        totalHundredths < 1 ||
        marksHundredths < 0 ||
        marksHundredths > totalHundredths) {
      throw ArgumentError('Enter valid subject and marks.');
    }
    final batches = await _db.query(
      'board_result_batches',
      columns: ['published'],
      where: 'id = ? AND school_id = ?',
      whereArgs: [batchId, schoolId],
      limit: 1,
    );
    if (batches.isEmpty) throw StateError('Board batch not found.');
    if (batches.first['published'] == 1) {
      throw StateError('Published results cannot be edited.');
    }
    final existing = await _db.query(
      'board_result_entries',
      columns: ['id'],
      where: 'batch_id = ? AND student_user_id = ? AND subject = ?',
      whereArgs: [batchId, studentUserId, subject.trim()],
      limit: 1,
    );
    final values = {
      'marks_hundredths': marksHundredths,
      'total_hundredths': totalHundredths,
      'grade_letter': _gradeLetter(marksHundredths, totalHundredths),
    };
    if (existing.isEmpty) {
      await _db.insert('board_result_entries', {
        'school_id': schoolId,
        'batch_id': batchId,
        'student_user_id': studentUserId,
        'subject': subject.trim(),
        ...values,
      });
    } else {
      await _db.update(
        'board_result_entries',
        values,
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    }
  }

  Future<void> publishBoardBatch(LocalUser actor, int batchId) async {
    final schoolId = _requireSchool(actor);
    if (!const {'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot publish board results.');
    }
    final entries = Sqflite.firstIntValue(
      await _db.rawQuery(
        'SELECT COUNT(*) FROM board_result_entries WHERE batch_id = ?',
        [batchId],
      ),
    );
    if ((entries ?? 0) == 0) {
      throw StateError('Add result entries before publishing.');
    }
    final changed = await _db.update(
      'board_result_batches',
      {'published': 1},
      where: 'id = ? AND school_id = ?',
      whereArgs: [batchId, schoolId],
    );
    if (changed != 1) throw StateError('Board batch not found.');
    await _logActivity(
      actor,
      'Published board results',
      entityType: 'board_batch',
      entityId: batchId,
    );
  }

  Future<List<Map<String, Object?>>> parentLogsFor(LocalUser viewer) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      filter = ' AND l.student_user_id = ?';
      args.add(viewer.id);
    }
    return _db.rawQuery('''
      SELECT l.*, u.full_name AS student_name, p.guardian_phone,
        s.full_name AS sent_by_name
      FROM parent_communication_logs l
      JOIN users u ON u.id = l.student_user_id
      LEFT JOIN student_profiles p ON p.user_id = l.student_user_id
      LEFT JOIN users s ON s.id = l.sent_by
      WHERE l.school_id = ?$filter ORDER BY l.id DESC
      ''', args);
  }

  Future<int> logParentMessage(
    LocalUser actor, {
    required int studentUserId,
    required String channel,
    required String templateType,
    required String message,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'FA',
      'Principal',
      'Finance',
      'IT_Admin',
    }.contains(actor.role)) {
      throw StateError('Your role cannot contact guardians.');
    }
    if (!const {'WhatsApp', 'SMS', 'Call'}.contains(channel)) {
      throw ArgumentError('Choose a valid contact channel.');
    }
    if (message.trim().isEmpty) throw ArgumentError('Enter a message.');
    final student = await _db.query(
      'users',
      columns: ['id'],
      where: "id = ? AND school_id = ? AND role = 'Student'",
      whereArgs: [studentUserId, schoolId],
      limit: 1,
    );
    if (student.isEmpty)
      throw ArgumentError('Select a student in this school.');
    return _db.insert('parent_communication_logs', {
      'school_id': schoolId,
      'student_user_id': studentUserId,
      'channel': channel,
      'template_type': templateType.trim().isEmpty
          ? 'General'
          : templateType.trim(),
      'message': message.trim(),
      'sent_by': actor.id,
    });
  }

  Future<void> setWhatsappConsent(
    LocalUser actor, {
    required int studentUserId,
    required bool consented,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'FA',
      'Principal',
      'Finance',
      'IT_Admin',
    }.contains(actor.role)) {
      throw StateError('Your role cannot update guardian consent.');
    }
    await _db.insert('parent_whatsapp_consents', {
      'student_user_id': studentUserId,
      'school_id': schoolId,
      'consented': consented ? 1 : 0,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<bool> whatsappConsentFor(LocalUser actor, int studentUserId) async {
    final schoolId = _requireSchool(actor);
    final rows = await _db.query(
      'parent_whatsapp_consents',
      columns: ['consented'],
      where: 'student_user_id = ? AND school_id = ?',
      whereArgs: [studentUserId, schoolId],
      limit: 1,
    );
    return rows.isNotEmpty && (rows.first['consented'] as int? ?? 0) == 1;
  }

  // ===========================================================================
  // ACTIVITY LOG, AVAILABILITY, FEE STRUCTURES & ANALYTICS
  // ===========================================================================

  Future<List<Map<String, Object?>>> activityLogFor(
    LocalUser viewer, {
    int limit = 200,
  }) async {
    if (!const {'IT_Admin', 'Principal'}.contains(viewer.role)) {
      throw StateError('Your role cannot view the audit log.');
    }
    final schoolId = _requireSchool(viewer);
    return _db.rawQuery(
      '''
      SELECT a.*, u.full_name AS user_name
      FROM activity_log a LEFT JOIN users u ON u.id = a.user_id
      WHERE a.school_id = ? ORDER BY a.id DESC LIMIT ?
      ''',
      [schoolId, limit],
    );
  }

  Future<List<Map<String, Object?>>> teacherAvailabilityFor(
    LocalUser viewer, {
    int? teacherId,
  }) async {
    final schoolId = _requireSchool(viewer);
    if (!const {
      'Teacher',
      'FA',
      'Principal',
      'IT_Admin',
    }.contains(viewer.role)) {
      throw StateError('Your role cannot view teacher availability.');
    }
    final target = teacherId ?? viewer.id;
    if (viewer.role == 'Teacher' && target != viewer.id) {
      throw StateError('You can only view your own availability.');
    }
    return _db.rawQuery(
      '''
      SELECT a.*, u.full_name AS teacher_name
      FROM teacher_availability a JOIN users u ON u.id = a.teacher_user_id
      WHERE a.school_id = ? AND a.teacher_user_id = ?
      ORDER BY a.day, a.start_minute
      ''',
      [schoolId, target],
    );
  }

  Future<int> saveTeacherAvailability(
    LocalUser actor, {
    required String day,
    required int startMinute,
    required int endMinute,
    String note = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (actor.role != 'Teacher') {
      throw StateError('Only a teacher can set their availability.');
    }
    if (!_schoolDays.contains(day) || day == 'Sunday') {
      throw ArgumentError('Choose a valid school day.');
    }
    if (startMinute < 0 || endMinute > 1440 || startMinute >= endMinute) {
      throw ArgumentError('Enter a valid time range.');
    }
    final id = await _db.insert('teacher_availability', {
      'school_id': schoolId,
      'teacher_user_id': actor.id,
      'day': day,
      'start_minute': startMinute,
      'end_minute': endMinute,
      'note': note.trim(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return id;
  }

  Future<void> deleteTeacherAvailability(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    final changed = await _db.delete(
      'teacher_availability',
      where: 'id = ? AND school_id = ? AND teacher_user_id = ?',
      whereArgs: [id, schoolId, actor.id],
    );
    if (changed != 1) throw StateError('Availability slot not found.');
  }

  Future<List<Map<String, Object?>>> feeStructuresFor(LocalUser actor) async {
    final schoolId = _requireSchool(actor);
    return _db.rawQuery(
      '''
      SELECT f.*, u.full_name AS created_by_name
      FROM fee_structures f LEFT JOIN users u ON u.id = f.created_by
      WHERE f.school_id = ? ORDER BY f.grade, f.title
      ''',
      [schoolId],
    );
  }

  Future<int> createFeeStructure(
    LocalUser actor, {
    required String grade,
    required String title,
    required int amountMinor,
    String description = '',
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot define fee structures.');
    }
    if (grade.trim().isEmpty || title.trim().isEmpty || amountMinor <= 0) {
      throw ArgumentError('Enter a grade, title, and positive amount.');
    }
    final id = await _db.insert('fee_structures', {
      'school_id': schoolId,
      'grade': grade.trim(),
      'title': title.trim(),
      'amount_minor': amountMinor,
      'description': description.trim(),
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Created fee structure',
      entityType: 'fee_structure',
      entityId: id,
      details: '${grade.trim()} · ${title.trim()}',
    );
    return id;
  }

  Future<void> deleteFeeStructure(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    if (!const {'Finance', 'IT_Admin', 'Principal'}.contains(actor.role)) {
      throw StateError('Your role cannot delete fee structures.');
    }
    final changed = await _db.delete(
      'fee_structures',
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    if (changed != 1) throw StateError('Fee structure not found.');
  }

  Future<List<Map<String, Object?>>> classAnalyticsFor(
    LocalUser actor, {
    required String grade,
    required String section,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'Teacher',
      'FA',
      'IT_Admin',
      'Principal',
    }.contains(actor.role)) {
      throw StateError('Your role cannot view class analytics.');
    }
    if (actor.role == 'Teacher' &&
        !await _teacherAssignedToClass(actor, grade, section)) {
      throw StateError('This class is not assigned to your teacher account.');
    }
    return _db.rawQuery(
      '''
      SELECT r.subject,
        COUNT(*) AS result_count,
        SUM(r.marks_hundredths) AS total_marks,
        SUM(r.total_hundredths) AS total_possible,
        SUM(CASE WHEN r.marks_hundredths * 100 >= r.total_hundredths * 40
          THEN 1 ELSE 0 END) AS pass_count,
        COUNT(DISTINCT r.student_user_id) AS student_count
      FROM exam_results r
      WHERE r.school_id = ? AND r.grade = ? AND r.section = ?
      GROUP BY r.subject ORDER BY r.subject
      ''',
      [schoolId, grade, section],
    );
  }

  Future<List<Map<String, Object?>>> previousRecordsFor(
    LocalUser viewer, {
    int? studentUserId,
  }) async {
    final schoolId = _requireSchool(viewer);
    final args = <Object?>[schoolId];
    var filter = '';
    if (viewer.role == 'Student') {
      filter = ' AND r.student_user_id = ?';
      args.add(viewer.id);
    } else if (studentUserId != null) {
      filter = ' AND r.student_user_id = ?';
      args.add(studentUserId);
    }
    return _db.rawQuery('''
      SELECT r.*, s.full_name AS student_name, s.username AS student_username,
        c.full_name AS created_by_name
      FROM student_previous_academic_records r
      JOIN users s ON s.id = r.student_user_id
      LEFT JOIN users c ON c.id = r.created_by
      WHERE r.school_id = ?$filter
      ORDER BY r.academic_year DESC, r.record_date DESC, r.id DESC
      ''', args);
  }

  Future<int> addPreviousRecord(
    LocalUser actor, {
    required int studentUserId,
    required String previousSchool,
    String previousGrade = '',
    String academicYear = '',
    required String recordType,
    String subjectName = '',
    required String title,
    String? recordDate,
    String details = '',
    int? marksHundredths,
    int? totalMarksHundredths,
    String? fileName,
    Uint8List? bytes,
  }) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'IT_Admin',
      'Principal',
      'FA',
      'Teacher',
    }.contains(actor.role)) {
      throw StateError('Your role cannot add previous academic records.');
    }
    const recordTypes = {
      'Subject',
      'Assignment',
      'Result',
      'Attendance',
      'Note',
      'Other',
    };
    if (!recordTypes.contains(recordType)) {
      throw ArgumentError('Choose a valid record type.');
    }
    if (previousSchool.trim().isEmpty || title.trim().isEmpty) {
      throw ArgumentError('Previous school and title are required.');
    }
    final date = recordDate?.trim() ?? '';
    if (date.isNotEmpty) {
      final parsed = DateTime.tryParse(date);
      if (parsed == null || parsed.toIso8601String().substring(0, 10) != date) {
        throw ArgumentError('Enter a valid record date.');
      }
    }
    if (marksHundredths != null &&
        totalMarksHundredths != null &&
        (marksHundredths < 0 ||
            totalMarksHundredths <= 0 ||
            marksHundredths > totalMarksHundredths)) {
      throw ArgumentError('Marks must be between 0 and the total.');
    }
    final upload = await _persistUpload(
      schoolId,
      bytes,
      fileName,
      'previous_records',
    );
    final id = await _db.insert('student_previous_academic_records', {
      'school_id': schoolId,
      'student_user_id': studentUserId,
      'previous_school': previousSchool.trim(),
      'previous_grade': previousGrade.trim(),
      'academic_year': academicYear.trim(),
      'record_type': recordType,
      'subject_name': subjectName.trim(),
      'title': title.trim(),
      'record_date': date.isEmpty ? null : date,
      'details': details.trim(),
      'marks_obtained_hundredths': marksHundredths,
      'total_marks_hundredths': totalMarksHundredths,
      'file_name': upload?.name,
      'file_path': upload?.path,
      'created_by': actor.id,
    });
    await _logActivity(
      actor,
      'Added previous academic record',
      entityType: 'student_previous_academic_records',
      entityId: id,
      details: title.trim(),
    );
    return id;
  }

  Future<void> deletePreviousRecord(LocalUser actor, int id) async {
    final schoolId = _requireSchool(actor);
    if (!const {
      'IT_Admin',
      'Principal',
      'FA',
      'Teacher',
    }.contains(actor.role)) {
      throw StateError('Your role cannot delete previous academic records.');
    }
    final changed = await _db.delete(
      'student_previous_academic_records',
      where: 'id = ? AND school_id = ?',
      whereArgs: [id, schoolId],
    );
    if (changed != 1) throw StateError('Previous record not found.');
  }

  Future<String> _schoolCodeForId(int schoolId) async {
    final rows = await _db.query(
      'schools',
      columns: ['code'],
      where: 'id = ? AND active = 1',
      whereArgs: [schoolId],
    );
    if (rows.isEmpty) throw StateError('The selected school is not active.');
    return rows.first['code']! as String;
  }

  Future<void> close() => _db.close();
}
