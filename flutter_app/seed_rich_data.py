import os

db_path = r'd:\Project\SchoolSync\flutter_app\lib\local_database.dart'
with open(db_path, 'r', encoding='utf-8') as f:
    text = f.read()

# Replace _seedSchool with rich demo data
old_seed_start = '''    final accounts = <(String, String, String)>[
      ('admin', '$schoolCode School Admin', 'IT_Admin'),
      ('principal', '$schoolCode Principal', 'Principal'),
      ('gr_user', '$schoolCode GR Office', 'GR_Office'),
      ('fa_user', '$schoolCode Faculty Advisor', 'FA'),
      ('teacher1', '$schoolCode Teacher', 'Teacher'),
      ('student1', '$schoolCode Student', 'Student'),
      ('finance_user', '$schoolCode Finance', 'Finance'),
    ];'''

new_seed_start = '''    final accounts = <(String, String, String)>[
      ('admin', '$schoolCode School Admin', 'IT_Admin'),
      ('principal', '$schoolCode Principal', 'Principal'),
      ('gr_user', '$schoolCode GR Office', 'GR_Office'),
      ('fa_user', '$schoolCode Faculty Advisor', 'FA'),
      ('teacher1', 'Sir Ahmed Khan', 'Teacher'),
      ('teacher2', 'Miss Sara Ali', 'Teacher'),
      ('teacher3', 'Sir Tariq Mahmood', 'Teacher'),
      ('teacher4', 'Miss Fatima Noor', 'Teacher'),
      ('teacher5', 'Sir Usman Zafar', 'Teacher'),
      ('student1', 'Muhammad Ali', 'Student'),
      ('student2', 'Bilal Hassan', 'Student'),
      ('student3', 'Zainab Fatima', 'Student'),
      ('student4', 'Hamza Ahmed', 'Student'),
      ('student5', 'Ayesha Siddiqui', 'Student'),
      ('student6', 'Usman Tariq', 'Student'),
      ('student7', 'Sara Khan', 'Student'),
      ('student8', 'Mustafa Raza', 'Student'),
      ('finance_user', '$schoolCode Finance', 'Finance'),
    ];'''

assert old_seed_start in text, "old_seed_start not found"
text = text.replace(old_seed_start, new_seed_start, 1)

# Now replace student profiles and teacher profiles seeding
old_profiles = '''    await txn.insert('student_profiles', {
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
    });'''

new_profiles = '''    // 8 Student profiles in 6-A
    final studentList = [
      ('student1', '06-001', 'Tariq Ali', '0300-1122334'),
      ('student2', '06-002', 'Hassan Raza', '0321-2233445'),
      ('student3', '06-003', 'Dr. Farooq', '0333-3344556'),
      ('student4', '06-004', 'Ahmed Bilal', '0345-4455667'),
      ('student5', '06-005', 'Siddiqui Sahab', '0312-5566778'),
      ('student6', '06-006', 'Tariq Jamil', '0301-6677889'),
      ('student7', '06-007', 'Imran Khan', '0322-7788990'),
      ('student8', '06-008', 'Raza Ali', '0334-8899001'),
    ];
    for (final s in studentList) {
      if (ids.containsKey(s.$1)) {
        await txn.insert('student_profiles', {
          'user_id': ids[s.$1],
          'school_id': schoolId,
          'grade': '6',
          'section': 'A',
          'roll_number': s.$2,
          'guardian_name': s.$3,
          'guardian_phone': s.$4,
        });
      }
    }

    // Teacher profiles
    final teacherList = [
      ('teacher1', 'Mathematics', '6-A'),
      ('teacher2', 'English', '6-A'),
      ('teacher3', 'Science', '6-A'),
      ('teacher4', 'Urdu', '6-A'),
      ('teacher5', 'Computer Studies', '6-A'),
    ];
    for (final t in teacherList) {
      if (ids.containsKey(t.$1)) {
        await txn.insert('teacher_profiles', {
          'user_id': ids[t.$1],
          'school_id': schoolId,
          'subjects': t.$2,
          'availability': 'Monday–Friday, 08:00–14:00',
          'assigned_grades': t.$3,
        });
      }
    }'''

assert old_profiles in text, "old_profiles not found"
text = text.replace(old_profiles, new_profiles, 1)

# Now replace course assignments and timetable seeding
old_courses_and_timetable = '''    final teacher = ids['teacher1']!;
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
    }'''

new_courses_and_timetable = '''    final principal = ids['principal']!;
    final finance = ids['finance_user']!;
    final t1 = ids['teacher1']!;
    final t2 = ids['teacher2'] ?? t1;
    final t3 = ids['teacher3'] ?? t1;
    final t4 = ids['teacher4'] ?? t1;
    final t5 = ids['teacher5'] ?? t1;

    // Course assignments for 6-A
    final coursesToSeed = [
      ('Mathematics', t1, 5),
      ('English', t2, 5),
      ('Science', t3, 4),
      ('Urdu', t4, 4),
      ('Computer Studies', t5, 3),
    ];
    for (final c in coursesToSeed) {
      await txn.insert('course_assignments', {
        'school_id': schoolId,
        'grade': '6',
        'section': 'A',
        'subject': c.$1,
        'teacher_user_id': c.$2,
        'weekly_periods': c.$3,
        'updated_by': principal,
      });
    }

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

    // Rich weekly timetable schedule
    final schedule = [
      ('Monday', 1, 'Mathematics', t1, 'Room 101'),
      ('Monday', 2, 'English', t2, 'Room 101'),
      ('Monday', 3, 'Science', t3, 'Science Lab'),
      ('Monday', 4, 'Computer Studies', t5, 'Computer Lab'),
      ('Monday', 5, 'Urdu', t4, 'Room 101'),

      ('Tuesday', 1, 'English', t2, 'Room 101'),
      ('Tuesday', 2, 'Mathematics', t1, 'Room 101'),
      ('Tuesday', 3, 'Science', t3, 'Science Lab'),
      ('Tuesday', 4, 'Urdu', t4, 'Room 101'),
      ('Tuesday', 5, 'Computer Studies', t5, 'Computer Lab'),

      ('Wednesday', 1, 'Science', t3, 'Science Lab'),
      ('Wednesday', 2, 'Mathematics', t1, 'Room 101'),
      ('Wednesday', 3, 'English', t2, 'Room 101'),
      ('Wednesday', 4, 'Computer Studies', t5, 'Computer Lab'),
      ('Wednesday', 5, 'Urdu', t4, 'Room 101'),

      ('Thursday', 1, 'Mathematics', t1, 'Room 101'),
      ('Thursday', 2, 'English', t2, 'Room 101'),
      ('Thursday', 3, 'Science', t3, 'Science Lab'),
      ('Thursday', 4, 'Urdu', t4, 'Room 101'),
      ('Thursday', 5, 'Physical Education', t1, 'Sports Ground'),

      ('Friday', 1, 'Urdu', t4, 'Room 101'),
      ('Friday', 2, 'English', t2, 'Room 101'),
      ('Friday', 3, 'Mathematics', t1, 'Room 101'),
      ('Friday', 4, 'Islamic Studies', t4, 'Room 101'),
    ];

    for (final s in schedule) {
      await txn.insert('timetable_entries', {
        'school_id': schoolId,
        'grade': '6',
        'section': 'A',
        'day': s.$1,
        'period': s.$2,
        'start_minute': 480 + ((s.$2 as int) - 1) * 45,
        'end_minute': 480 + (s.$2 as int) * 45,
        'subject': s.$3,
        'teacher_user_id': s.$4,
        'room': s.$5,
        'created_by': principal,
      });
    }

    // Demo admissions
    await txn.insert('admission_applications', {
      'school_id': schoolId,
      'applicant_name': 'Ibrahim Khalil',
      'guardian_name': 'Khalil Ahmed',
      'guardian_phone': '0300-8877665',
      'applied_grade': '7',
      'applied_section': 'A',
      'date_of_birth': '2012-04-10',
      'gender': 'Male',
      'address': 'House 14, Street 3, Garden Town',
      'status': 'Pending Review',
    });
    await txn.insert('admission_applications', {
      'school_id': schoolId,
      'applicant_name': 'Dua Zahra',
      'guardian_name': 'Zahid Hussain',
      'guardian_phone': '0321-4455667',
      'applied_grade': '6',
      'applied_section': 'A',
      'date_of_birth': '2013-09-22',
      'gender': 'Female',
      'address': 'Model Town, Block B',
      'status': 'Approved',
    });
    await txn.insert('admission_applications', {
      'school_id': schoolId,
      'applicant_name': 'Rayyan Malik',
      'guardian_name': 'Malik Farooq',
      'guardian_phone': '0333-1122334',
      'applied_grade': '8',
      'applied_section': 'B',
      'date_of_birth': '2011-12-05',
      'gender': 'Male',
      'address': 'Defence Phase 2, Lane 4',
      'status': 'Enrolled',
    });'''

assert old_courses_and_timetable in text, "old_courses_and_timetable not found"
text = text.replace(old_courses_and_timetable, new_courses_and_timetable, 1)

# Multiple fee charges
old_fees = '''    final feeId = await txn.insert('fee_charges', {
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
    });'''

new_fees = '''    // Fee 1: Monthly Tuition - Paid
    final fee1 = await txn.insert('fee_charges', {
      'school_id': schoolId,
      'student_user_id': ids['student1']!,
      'title': 'Monthly Tuition Fee - Muhammad Ali',
      'description': 'Grade 6-A Tuition Fee',
      'amount_minor': 650000,
      'due_date': _today(),
      'created_by': finance,
    });
    await txn.insert('fee_payments', {
      'school_id': schoolId,
      'charge_id': fee1,
      'amount_minor': 650000,
      'payment_date': _today(),
      'method': 'Cash',
      'reference': 'REC-1001',
      'received_by': finance,
    });

    // Fee 2: Mid-Term Exam Fee - Unpaid
    if (ids.containsKey('student2')) {
      await txn.insert('fee_charges', {
        'school_id': schoolId,
        'student_user_id': ids['student2']!,
        'title': 'Mid-Term Exam Fee - Bilal Hassan',
        'description': 'Term Examination & Paper Fee',
        'amount_minor': 250000,
        'due_date': _today(),
        'created_by': finance,
      });
    }

    // Fee 3: Lab Fee - Partial
    if (ids.containsKey('student3')) {
      final fee3 = await txn.insert('fee_charges', {
        'school_id': schoolId,
        'student_user_id': ids['student3']!,
        'title': 'Computer Lab Fee - Zainab Fatima',
        'description': 'Annual IT & Lab Charges',
        'amount_minor': 300000,
        'due_date': _today(),
        'created_by': finance,
      });
      await txn.insert('fee_payments', {
        'school_id': schoolId,
        'charge_id': fee3,
        'amount_minor': 150000,
        'payment_date': _today(),
        'method': 'Online',
        'reference': 'EP-88741',
        'received_by': finance,
      });
    }

    // Fee 4: Sports Fee - Overdue
    if (ids.containsKey('student4')) {
      await txn.insert('fee_charges', {
        'school_id': schoolId,
        'student_user_id': ids['student4']!,
        'title': 'Sports & Activity Fee - Hamza Ahmed',
        'description': 'Annual Sports Kit & Ground Fee',
        'amount_minor': 200000,
        'due_date': '2026-10-01',
        'created_by': finance,
      });
    }'''

assert old_fees in text, "old_fees not found"
text = text.replace(old_fees, new_fees, 1)

with open(db_path, 'w', encoding='utf-8') as f:
    f.write(text)

print('Successfully upgraded demo data in local_database.dart!')
