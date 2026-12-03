import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:schoolsync_flutter/data_repository.dart';
import 'package:schoolsync_flutter/local_database.dart';
import 'package:schoolsync_flutter/screens/admissions_screen.dart';
import 'package:schoolsync_flutter/screens/attendance_screen.dart';
import 'package:schoolsync_flutter/screens/student_attendance_screen.dart';
import 'package:schoolsync_flutter/screens/teacher_attendance_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void testWithTimeout(String description, Future<void> Function() body) {
  test(description, body, timeout: const Timeout(Duration(minutes: 2)));
}

void main() {
  late LocalDatabase database;
  late Directory documentsDirectory;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    documentsDirectory = await Directory.systemTemp.createTemp(
      'schoolsync-test-documents-',
    );
    database = await LocalDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
      documentsDirectory: documentsDirectory.path,
      seedExtendedDemoData: false,
    );
  });

  tearDown(() async {
    await database.close();
    await documentsDirectory.delete(recursive: true);
  });

  testWithTimeout(
    'guardian contact history can only be read and recorded by hub staff',
    () async {
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final students = await database.studentAccounts(admin);
      final studentId = students.first['id'] as int;
      for (final role in ['Student', 'GR_Office', 'FA', 'Finance']) {
        final denied = LocalUser(
          id: studentId,
          schoolId: admin.schoolId,
          schoolCode: 'DEMO',
          username: 'test',
          name: 'Test',
          role: role,
          schoolName: admin.schoolName,
        );
        await expectLater(database.parentLogsFor(denied), throwsStateError);
        await expectLater(
          database.logParentMessage(
            denied,
            studentUserId: studentId,
            channel: 'Call',
            templateType: 'General',
            message: 'Follow up',
          ),
          throwsStateError,
        );
      }
      final id = await database.logParentMessage(
        admin,
        studentUserId: studentId,
        channel: 'Call',
        templateType: 'General',
        message: 'Follow up',
      );
      expect(
        (await database.parentLogsFor(admin))
            .firstWhere((r) => r['id'] == id)['message'],
        'Follow up',
      );
    },
  );

  testWithTimeout(
    'demo credentials authenticate for the selected school and role',
    () async {
      final admin = await database.authenticate(
        schoolCode: 'demo',
        username: 'admin',
        password: demoPassword,
      );
      final student = await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      );
      final wrongSchool = await database.authenticate(
        schoolCode: 'NO-SUCH-SCHOOL',
        username: 'admin',
        password: demoPassword,
      );
      final wrongPassword = await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: 'not-the-password',
      );

      expect(admin?.role, 'IT_Admin');
      expect(admin?.isPlatformAdmin, isFalse);
      expect(student?.role, 'Student');
      expect(wrongSchool, isNull);
      expect(wrongPassword, isNull);
    },
  );

  test(
    'extended demo seed fills classes and preserves custom-school accounts',
    () async {
      final path = p.join(documentsDirectory.path, 'extended-demo.db');
      var expanded = await LocalDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: path,
        documentsDirectory: documentsDirectory.path,
      );
      try {
        final admin = (await expanded.authenticate(
          schoolCode: 'DEMO',
          username: 'admin',
          password: demoPassword,
        ))!;
        final students = await expanded.studentAccounts(admin);
        final classCounts = <String, int>{};
        for (final student in students) {
          final key = '${student['grade']}-${student['section']}';
          classCounts.update(key, (count) => count + 1, ifAbsent: () => 1);
        }
        for (final grade in ['6', '7', '8', '9', '10', '11', '12']) {
          for (final section in ['A', 'B']) {
            expect(classCounts['$grade-$section'], 12);
          }
        }

        final student = (await expanded.authenticate(
          schoolCode: 'DEMO',
          username: 'student1',
          password: demoPassword,
        ))!;
        final history = await expanded.studentAttendanceFor(student);
        expect(history.length, greaterThanOrEqualTo(15));
        expect(history.any((entry) => entry['status'] == 'Absent'), isTrue);
        expect(history.any((entry) => entry['status'] == 'Present'), isTrue);

        final subjectTeacher = (await expanded.authenticate(
          schoolCode: 'DEMO',
          username: 'demo_teacher_g12_urdu',
          password: demoPassword,
        ))!;
        expect(await expanded.classesFor(subjectTeacher), hasLength(2));
        final boardBatches = (await expanded.boardBatchesFor(admin))
            .where(
              (batch) =>
                  batch['exam_type'] == 'External Board' &&
                  ['11', '12'].contains(batch['grade']),
            )
            .toList();
        expect(boardBatches, hasLength(2));
        expect(
          boardBatches.every((batch) => batch['entry_count'] == 96),
          isTrue,
        );
        final internalExams = (await expanded.examsFor(admin)).where(
          (exam) =>
              exam['exam_type'] == 'Mid-Term' &&
              ['9', '10', '11', '12'].contains(exam['grade']),
        );
        expect(internalExams.length, 16);
        final gradeNineStudentAccount = students.firstWhere(
          (entry) => entry['grade'] == '9',
        );
        final gradeNineStudent = (await expanded.authenticate(
          schoolCode: 'DEMO',
          username: gradeNineStudentAccount['username']! as String,
          password: demoPassword,
        ))!;
        expect(
          (await expanded.examResultsFor(gradeNineStudent))
              .where((result) => result['exam_type'] == 'Mid-Term')
              .length,
          4,
        );

        await expanded.createAccount(
          admin,
          username: 'custom_teacher_retained',
          name: 'Custom Teacher',
          role: 'Teacher',
          password: 'Custom123!',
          grade: '6',
          section: 'A',
        );
        await expanded.close();
        final rawDatabase = await databaseFactoryFfi.openDatabase(path);
        final customSchoolId = await rawDatabase.insert('schools', {
          'code': 'CUSTOM',
          'name': 'Custom School',
          'address': '',
        });
        await rawDatabase.update(
          'users',
          {'school_id': customSchoolId, 'login_school_code': 'CUSTOM'},
          where: 'username = ?',
          whereArgs: ['custom_teacher_retained'],
        );
        await rawDatabase.close();

        expanded = await LocalDatabase.open(
          factory: databaseFactoryFfi,
          databasePath: path,
          documentsDirectory: documentsDirectory.path,
        );
        final retained = await expanded.authenticate(
          schoolCode: 'DEMO',
          username: 'admin',
          password: demoPassword,
        );
        expect(retained, isNotNull);
        final customAccounts = await expanded.schoolOverviewFor(retained!);
        expect(customAccounts.single['student_count'], 168);
        final customUserRows = await expanded.studentAccounts(retained);
        expect(customUserRows, hasLength(168));
        final rawCheck = await databaseFactoryFfi.openDatabase(path);
        final preservedCustomUser = await rawCheck.query(
          'users',
          columns: ['id', 'login_school_code'],
          where: 'username = ?',
          whereArgs: ['custom_teacher_retained'],
          limit: 1,
        );
        expect(preservedCustomUser.single['login_school_code'], 'CUSTOM');
        expect(
          await rawCheck.query(
            'schools',
            where: 'code = ?',
            whereArgs: ['CUSTOM'],
          ),
          hasLength(1),
        );
        await rawCheck.close();
      } finally {
        await expanded.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWithTimeout(
    'platform administrator has its own salted login and access scope',
    () async {
      final platformAdmin = await database.authenticate(
        schoolCode: platformAdminCode,
        username: '1',
        password: platformAdminPassword,
      );
      final wrongPassword = await database.authenticate(
        schoolCode: platformAdminCode,
        username: '1',
        password: demoPassword,
      );

      expect(platformAdmin?.id, 1);
      expect(platformAdmin?.role, 'Platform_Admin');
      expect(platformAdmin?.isPlatformAdmin, isTrue);
      expect(wrongPassword, isNull);
    },
  );

  testWithTimeout('unprovisioned school codes cannot authenticate', () async {
    final northLogin = await database.authenticate(
      schoolCode: 'NORTH',
      username: 'student1',
      password: demoPassword,
    );
    final demoLogin = await database.authenticate(
      schoolCode: 'DEMO',
      username: 'student1',
      password: demoPassword,
    );
    expect(northLogin, isNull);
    expect(demoLogin, isNotNull);

    await expectLater(
      database.createSchool(
        demoLogin!,
        name: 'North School',
        code: 'NORTH',
        adminUsername: 'north_admin',
        adminName: 'North Admin',
        adminPassword: 'NorthAdmin123!',
        subscriptionExpiresOn: '2035-12-31',
      ),
      throwsA(isA<StateError>()),
    );
  });

  testWithTimeout('private student records stay within their school', () async {
    final teacher = (await database.authenticate(
      schoolCode: 'DEMO',
      username: 'teacher1',
      password: demoPassword,
    ))!;
    final demoStudent = (await database.authenticate(
      schoolCode: 'DEMO',
      username: 'student1',
      password: demoPassword,
    ))!;
    await database.createRecord(
      teacher,
      type: 'Results',
      title: 'Private isolation check',
      details: 'Demo campus only',
      status: 'Published',
      ownerUsername: 'student1',
      targetGrade: '6',
      targetSection: 'A',
    );

    final demoResults = await database.recordsFor(demoStudent, 'Results');
    expect(
      demoResults.any((record) => record['title'] == 'Private isolation check'),
      isTrue,
    );
  });

  testWithTimeout(
    'exam marks are saved for assigned students and isolated by school',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final finance = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'finance_user',
        password: demoPassword,
      ))!;

      final demoRoster = await database.studentsInClass(
        teacher,
        grade: '6',
        section: 'A',
      );
      await database.saveExamResults(
        teacher,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        examType: 'Quiz',
        examDate: '2026-11-24',
        totalHundredths: 5000,
        marksByStudent: {student.id: 4250},
      );

      final saved = await database.examResultsFor(student);
      expect(
        saved.any(
          (result) =>
              result['exam_type'] == 'Quiz' &&
              result['marks_hundredths'] == 4250 &&
              result['total_hundredths'] == 5000,
        ),
        isTrue,
      );
      expect(
        (await database.examResultsFor(teacher))
            .any((result) => result['exam_type'] == 'Quiz'),
        isTrue,
      );
      await expectLater(
        database.examResultsFor(finance),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.saveExamResults(
          teacher,
          grade: '6',
          section: 'A',
          subject: 'Mathematics',
          examType: 'Quiz',
          examDate: '2026-11-26',
          totalHundredths: 5000,
          marksByStudent: {demoRoster.first['id']! as int: 5001},
        ),
        throwsA(isA<ArgumentError>()),
      );

      await database.saveExamResults(
        teacher,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        examType: 'Quiz',
        examDate: '2026-11-24',
        totalHundredths: 5000,
        marksByStudent: {student.id: 4500},
      );
      expect(
        (await database.examResultsFor(student))
            .where(
              (result) =>
                  result['exam_type'] == 'Quiz' &&
                  result['exam_date'] == '2026-11-24',
            )
            .single['marks_hundredths'],
        4500,
      );
    },
  );

  testWithTimeout(
    'teachers see only approved student leave for classes with first period',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final advisor = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'fa_user',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final scheduledClass = (await database.timetableFor(teacher)).firstWhere(
        (entry) =>
            entry['grade'] == '6' &&
            entry['section'] == 'A' &&
            entry['period'] == 1,
      );
      final weekdayNames = const [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
      ];
      final targetWeekday =
          weekdayNames.indexOf(scheduledClass['day'] as String) + 1;
      final today = DateTime.now();
      final date = today
          .add(Duration(days: (targetWeekday - today.weekday + 7) % 7))
          .toIso8601String()
          .substring(0, 10);

      final approvedRequestId = await database.createLeaveRequest(
        student,
        leaveType: 'Personal',
        startDate: date,
        endDate: date,
        reason: 'Approved student request',
      );
      await database.reviewLeaveRequest(
        advisor,
        approvedRequestId,
        status: 'Approved',
      );
      await database.createLeaveRequest(
        student,
        leaveType: 'Personal',
        startDate: date,
        endDate: date,
        reason: 'Pending student request',
      );
      await database.createLeaveRequest(
        teacher,
        leaveType: 'Personal',
        startDate: date,
        endDate: date,
        reason: 'Teacher request',
      );

      final studentRequests = await database.studentLeaveRequestsFor(teacher);
      expect(studentRequests, hasLength(1));
      expect(studentRequests.single['requester_user_id'], student.id);
      expect(studentRequests.single['reason'], 'Approved student request');

      final ownRequests = await database.leaveRequestsFor(teacher);
      expect(ownRequests, hasLength(1));
      expect(ownRequests.single['requester_user_id'], teacher.id);
      await expectLater(
        database.studentLeaveRequestsFor(student),
        throwsA(isA<StateError>()),
      );
    },
  );

  testWithTimeout(
    'Faculty Advisor schedules grade exams with role and school isolation',
    () async {
      final facultyAdvisor = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'fa_user',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;

      await database.scheduleExam(
        facultyAdvisor,
        grade: '6',
        subject: 'Mathematics',
        examType: 'Quiz',
        examDate: '2027-01-21',
        startMinute: 600,
        endMinute: 660,
        room: 'Room 6A',
      );
      final studentExams = await database.examsFor(student);
      expect(
        studentExams.any(
          (exam) =>
              exam['exam_type'] == 'Quiz' &&
              exam['exam_date'] == '2027-01-21' &&
              exam['start_minute'] == 600,
        ),
        isTrue,
      );
      expect(
        (await database.examsFor(teacher))
            .any((exam) => exam['exam_date'] == '2027-01-21'),
        isTrue,
      );
      await expectLater(
        database.scheduleExam(
          facultyAdvisor,
          grade: '6',
          subject: 'Mathematics',
          examType: 'Quiz',
          examDate: '2027-01-21',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.scheduleExam(
          teacher,
          grade: '6',
          subject: 'Mathematics',
          examType: 'Mid-Term',
          examDate: '2027-01-22',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.scheduleExam(
          facultyAdvisor,
          grade: '6',
          subject: 'Mathematics',
          examType: 'Final-Term',
          examDate: '2027-01-23',
          startMinute: 660,
          endMinute: 600,
        ),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  testWithTimeout(
    'teacher assignments are limited to assigned class rosters',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final classStudent = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      await database.createAccount(
        admin,
        username: 'student7',
        name: 'Student in another class',
        role: 'Student',
        password: 'Student123!',
        grade: '7',
        section: 'B',
      );
      final otherStudent = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student7',
        password: 'Student123!',
      ))!;

      await database.createRecord(
        teacher,
        type: 'Assignments',
        title: 'Grade 6 worksheet',
        details: 'Complete exercise 2.',
        status: 'Open',
        targetGrade: '6',
        targetSection: 'A',
      );
      expect(
        (await database.recordsFor(
          classStudent,
          'Assignments',
        )).any((record) => record['title'] == 'Grade 6 worksheet'),
        isTrue,
      );
      expect(
        (await database.recordsFor(
          otherStudent,
          'Assignments',
        )).any((record) => record['title'] == 'Grade 6 worksheet'),
        isFalse,
      );
      await expectLater(
        database.createRecord(
          teacher,
          type: 'Assignments',
          title: 'Unauthorized class work',
          details: '',
          status: 'Open',
          targetGrade: '7',
          targetSection: 'B',
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  testWithTimeout(
    'attendance is class-authorized and updates without duplicates',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      await database.createAccount(
        admin,
        username: 'student7',
        name: 'Student Outside Assigned Class',
        role: 'Student',
        password: 'Student123!',
        grade: '7',
        section: 'B',
      );
      final outsider = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student7',
        password: 'Student123!',
      ))!;
      final date = _today();

      await database.saveStudentAttendance(
        teacher,
        grade: '6',
        section: 'A',
        date: date,
        statuses: {student.id: 'Absent'},
        subject: 'Mathematics',
      );
      await database.saveStudentAttendance(
        teacher,
        grade: '6',
        section: 'A',
        date: date,
        statuses: {student.id: 'Late'},
        subject: 'Mathematics',
      );

      final history = await database.studentAttendanceFor(student);
      final todayHistory = history
          .where((entry) => entry['attendance_date'] == date)
          .toList();
      expect(todayHistory, hasLength(1));
      expect(todayHistory.single['status'], 'Late');
      await expectLater(
        database.saveStudentAttendance(
          teacher,
          grade: '6',
          section: 'A',
          date: date,
          statuses: {outsider.id: 'Present'},
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.saveStudentAttendance(
          teacher,
          grade: '7',
          section: 'B',
          date: date,
          statuses: {outsider.id: 'Present'},
        ),
        throwsA(isA<StateError>()),
      );
      final weekday = DateTime.now().weekday;
      if (weekday <= 5) {
        final advisor = (await database.authenticate(
          schoolCode: 'DEMO',
          username: 'fa_user',
          password: demoPassword,
        ))!;
        const weekdays = [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
        ];
        await database.assignCourse(
          advisor,
          grade: '6',
          section: 'A',
          subject: 'Science',
          teacherId: teacher.id,
          weeklyPeriods: 2,
        );
        await database.addTimetableEntry(
          advisor,
          grade: '6',
          section: 'A',
          day: weekdays[weekday - 1],
          period: 3,
          subject: 'Science',
          teacherId: teacher.id,
        );
        await expectLater(
          database.saveStudentAttendance(
            teacher,
            grade: '6',
            section: 'A',
            date: date,
            statuses: {student.id: 'Present'},
            subject: 'Science',
          ),
          throwsA(isA<StateError>()),
        );
      }
    },
  );

  testWithTimeout(
    'IT Admin attendance override updates existing records and audits reason',
    () async {
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final date = _today();

      await database.saveStudentAttendance(
        admin,
        grade: '6',
        section: 'A',
        date: date,
        statuses: {student.id: 'Absent'},
        subject: 'Mathematics',
      );
      final classes = await database.attendanceOverrideClassesFor(
        admin,
        date: date,
      );
      expect(
        classes.any(
          (entry) =>
              entry['grade'] == '6' &&
              entry['section'] == 'A' &&
              entry['subject'] == 'Mathematics',
        ),
        isTrue,
      );

      await expectLater(
        database.overrideStudentAttendance(
          teacher,
          grade: '6',
          section: 'A',
          subject: 'Mathematics',
          date: date,
          statuses: {student.id: 'Present'},
          reason: 'Correcting a record',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.overrideStudentAttendance(
          admin,
          grade: '6',
          section: 'A',
          subject: 'Mathematics',
          date: date,
          statuses: {student.id: 'Present'},
          reason: '   ',
        ),
        throwsA(isA<ArgumentError>()),
      );

      final changed = await database.overrideStudentAttendance(
        admin,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        date: date,
        statuses: {student.id: 'Present'},
        reason: 'Correcting a record',
      );
      expect(changed, 1);
      final history = await database.studentAttendanceFor(student);
      expect(
        history.singleWhere(
          (entry) => entry['attendance_date'] == date,
        )['status'],
        'Present',
      );
      final activity = await database.activityLogFor(admin);
      expect(activity.first['action'], 'Attendance overridden');
      expect(activity.first['details'], contains('Correcting a record'));

      await expectLater(
        database.overrideStudentAttendance(
          admin,
          grade: '6',
          section: 'A',
          subject: 'Mathematics',
          date: date,
          statuses: {student.id + 100000: 'Absent'},
          reason: 'Must not create a record',
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  testWithTimeout('school leave policy persists, validates ranges, and updates payroll allowance', () async {
    final admin = (await database.authenticate(
      schoolCode: 'DEMO',
      username: 'admin',
      password: demoPassword,
    ))!;
    final teacher = (await database.authenticate(
      schoolCode: 'DEMO',
      username: 'teacher1',
      password: demoPassword,
    ))!;

    final defaults = await database.schoolLeavePolicyFor(admin);
    expect(defaults['student_fa_threshold_days'], 2);
    expect(defaults['permanent_teacher_annual_days'], 20);
    expect(defaults['contract_teacher_annual_days'], 10);

    await database.setPayrollProfile(
      admin,
      teacherUserId: teacher.id,
      baseMinor: 100000,
      allowancesMinor: 0,
      deductionsMinor: 0,
    );
    await database.saveSchoolLeavePolicy(
      admin,
      studentFaThresholdDays: 4,
      permanentTeacherAnnualDays: 24,
      contractTeacherAnnualDays: 12,
    );
    final policy = await database.schoolLeavePolicyFor(admin);
    expect(policy['student_fa_threshold_days'], 4);
    final profiles = await database.payrollProfilesFor(admin);
    expect(profiles.single['annual_leave_days'], 24);
    final activity = await database.activityLogFor(admin);
    expect(activity.first['action'], 'Leave policy updated');

    await expectLater(
      database.saveSchoolLeavePolicy(
        admin,
        studentFaThresholdDays: 367,
        permanentTeacherAnnualDays: 24,
        contractTeacherAnnualDays: 12,
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  testWithTimeout(
    'faculty advisor can save and review school-scoped teacher attendance',
    () async {
      final advisor = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'fa_user',
        password: demoPassword,
      ))!;
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final teachers = await database.teacherAccounts(advisor);
      expect(teachers.map((row) => row['id']), contains(teacher.id));

      await database.saveTeacherAttendance(
        advisor,
        date: _today(),
        statuses: {teacher.id: 'Present'},
      );
      await database.saveTeacherAttendance(
        advisor,
        date: _today(),
        statuses: {teacher.id: 'Late'},
      );

      final history = await database.teacherAttendanceFor(advisor);
      expect(
        history.singleWhere((row) => row['id'] == teacher.id)['status'],
        'Late',
      );
    },
  );

  testWithTimeout(
    'teacher documents persist and are visible only to the assigned class',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final bytes = Uint8List.fromList(
        utf8.encode('%PDF-1.4\nDemo course note'),
      );

      final id = await database.saveDocument(
        teacher,
        title: 'Chapter notes',
        description: 'Lesson summary',
        grade: '6',
        section: 'A',
        subject: 'Science',
        fileName: 'chapter.pdf',
        bytes: bytes,
      );
      final documents = await database.documentsFor(student);
      expect(documents, hasLength(1));
      expect(documents.single['id'], id);
      expect(
        await File(await database.documentPathFor(student, id)).exists(),
        isTrue,
      );
      final pptxBytes = Uint8List.fromList([0x50, 0x4b, 0x03, 0x04, 1, 2]);
      final presentationId = await database.saveDocument(
        teacher,
        title: 'Lesson slides',
        description: '',
        grade: '6',
        section: 'A',
        subject: 'Science',
        fileName: 'lesson.pptx',
        bytes: pptxBytes,
      );
      expect(
        await File(await database.documentPathFor(student, presentationId))
            .readAsBytes(),
        pptxBytes,
      );

      await expectLater(
        database.saveDocument(
          teacher,
          title: 'Outside class',
          description: '',
          grade: '7',
          section: 'B',
          subject: '',
          fileName: 'outside.pdf',
          bytes: bytes,
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.saveDocument(
          teacher,
          title: 'Invalid content',
          description: '',
          grade: '6',
          section: 'A',
          subject: '',
          fileName: 'notes.pdf',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  testWithTimeout('platform administrator provisions, suspends, and extends schools', () async {
    final platformAdmin = (await database.authenticate(
      schoolCode: platformAdminCode,
      username: '1',
      password: platformAdminPassword,
    ))!;
    final today = DateTime.now();
    final expiry = today.add(const Duration(days: 1));
    final expiryText =
        '${expiry.year.toString().padLeft(4, '0')}-${expiry.month.toString().padLeft(2, '0')}-${expiry.day.toString().padLeft(2, '0')}';
    final schoolId = await database.createSchool(
      platformAdmin,
      name: 'Westside School',
      code: 'WEST',
      address: 'West District',
      adminUsername: 'west_admin',
      adminName: 'West Administrator',
      adminPassword: 'WestAdmin123!',
      subscriptionExpiresOn: expiryText,
    );
    final schoolList = await database.schoolsFor(platformAdmin);
    expect(schoolList.map((school) => school['code']), contains('WEST'));
    expect(
      schoolList.firstWhere((school) => school['code'] == 'WEST')['status'],
      'Active',
    );
    expect(
      (await database.authenticate(
        schoolCode: 'WEST',
        username: 'west_admin',
        password: 'WestAdmin123!',
      ))?.role,
      'IT_Admin',
    );
    final schoolAccounts = await database.usersFor(
      platformAdmin,
      schoolId: schoolId,
    );
    final schoolAdmin = schoolAccounts.singleWhere(
      (account) => account['username'] == 'west_admin',
    );
    expect(schoolAdmin['user_type'], 'IT_Admin');
    expect(schoolAdmin['is_active'], isTrue);
    await database.updateAccount(
      platformAdmin,
      userId: schoolAdmin['id']! as int,
      name: 'West School Administrator',
      newPassword: 'WestAdmin456!',
    );
    expect(
      (await database.authenticate(
        schoolCode: 'WEST',
        username: 'west_admin',
        password: 'WestAdmin456!',
      ))?.name,
      'West School Administrator',
    );

    final extendedExpiry = await database.extendSchoolAccess(
      platformAdmin,
      schoolId: schoolId,
      extensionDays: 30,
    );
    expect(DateTime.parse(extendedExpiry).isAfter(DateTime.now()), isTrue);

    await database.setSchoolActive(
      platformAdmin,
      schoolId: schoolId,
      active: false,
    );
    expect(
      await database.authenticate(
        schoolCode: 'WEST',
        username: 'west_admin',
        password: 'WestAdmin123!',
      ),
      isNull,
    );
    await database.setSchoolActive(
      platformAdmin,
      schoolId: schoolId,
      active: true,
    );

    final grOffice = (await database.authenticate(
      schoolCode: 'DEMO',
      username: 'gr_user',
      password: demoPassword,
    ))!;
    await expectLater(
      database.createAccount(
        grOffice,
        username: 'unauthorized_teacher',
        name: 'Unauthorized Teacher',
        role: 'Teacher',
        password: 'DemoTeacher123!',
      ),
      throwsA(isA<StateError>()),
    );
  });

  testWithTimeout(
    'admissions support corrections, school-scoped review, and enrollment',
    () async {
      final grOffice = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'gr_user',
        password: demoPassword,
      ))!;
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      expect(await database.admissionIntakeOpenFor(admin), isFalse);
      expect(await database.admissionIntakeOpenFor(grOffice), isFalse);
      await expectLater(
        database.setAdmissionIntakeOpen(grOffice, isOpen: true),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.createAdmission(
          grOffice,
          applicantName: 'Closed Intake Applicant',
          guardianName: 'Parent',
          appliedGrade: '7',
          appliedSection: 'B',
        ),
        throwsA(isA<StateError>()),
      );
      await database.setAdmissionIntakeOpen(admin, isOpen: true);
      expect(await database.admissionIntakeOpenFor(grOffice), isTrue);
      await expectLater(
        database.createAdmission(
          grOffice,
          applicantName: 'Invalid Date Applicant',
          guardianName: 'Parent',
          appliedGrade: '7',
          appliedSection: 'B',
          dateOfBirth: '15-04-2013',
        ),
        throwsA(isA<ArgumentError>()),
      );
      final applicationId = await database.createAdmission(
        grOffice,
        applicantName: 'Amina Khan',
        guardianName: 'Imran Khan',
        guardianPhone: '03001234567',
        appliedGrade: '7',
        appliedSection: 'B',
        dateOfBirth: '2013-04-15',
        gender: 'Female',
        address: 'Demo Street',
      );
      final created = (await database.admissionsFor(grOffice)).single;
      expect(
        created['application_ref'],
        'DEMO-AD-${applicationId.toString().padLeft(5, '0')}',
      );
      expect(created['status'], 'Pending Review');

      await expectLater(
        database.reviewAdmission(
          grOffice,
          applicationId: applicationId,
          status: 'Approved',
        ),
        throwsA(isA<StateError>()),
      );

      await database.reviewAdmission(
        admin,
        applicationId: applicationId,
        status: 'Corrections Requested',
        note: 'Confirm the grade and guardian contact.',
      );
      expect(
        (await database.admissionsFor(grOffice)).single['status'],
        'Corrections Requested',
      );
      await database.reviseAdmission(
        grOffice,
        applicationId: applicationId,
        applicantName: 'Amina Khan',
        guardianName: 'Imran Khan',
        guardianPhone: '03007654321',
        appliedGrade: '7',
        appliedSection: 'B',
        dateOfBirth: '2013-04-15',
        gender: 'Female',
        address: 'Updated address',
      );
      await database.reviewAdmission(
        admin,
        applicationId: applicationId,
        status: 'Approved',
      );
      await database.enrollAdmission(
        admin,
        applicationId: applicationId,
        username: 'amina-khan',
        password: 'AminaPass123!',
        rollNumber: '7-B-001',
      );

      final enrolled = (await database.admissionsFor(admin)).single;
      expect(enrolled['status'], 'Enrolled');
      expect(enrolled['student_username'], 'amina-khan');
      final student = await database.authenticate(
        schoolCode: 'DEMO',
        username: 'amina-khan',
        password: 'AminaPass123!',
      );
      expect(student?.role, 'Student');
      expect(student?.schoolId, admin.schoolId);
      final roster = await database.studentAccounts(
        admin,
        schoolId: admin.schoolId,
      );
      expect(
        roster.any(
          (row) =>
              row['username'] == 'amina-khan' &&
              row['grade'] == '7' &&
              row['section'] == 'B' &&
              row['roll_number'] == '7-B-001',
        ),
        isTrue,
      );
      await database.setAdmissionIntakeOpen(admin, isOpen: false);
      expect(await database.admissionIntakeOpenFor(admin), isFalse);
    },
  );

  testWidgets('IT Admin can open and close admission intake from the screen', (
    tester,
  ) async {
    final admin = (await tester.runAsync(
      () => database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ),
    ))!;
    final repository = DataRepository(database);
    await tester.pumpWidget(
      MaterialApp(
        home: AdmissionsScreen(repository: repository, user: admin),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    Future<void> confirmIntakeChange(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
    }

    await confirmIntakeChange('Open admissions');
    expect(find.text('Admission intake OPEN'), findsOneWidget);

    await confirmIntakeChange('Close admissions');
    expect(find.text('Admission intake CLOSED'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('students see personal attendance history only', (tester) async {
    final student = (await tester.runAsync(
      () => database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ),
    ))!;
    final repository = DataRepository(database);
    await tester.pumpWidget(
      MaterialApp(
        home: StudentAttendanceScreen(repository: repository, user: student),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(find.text('My Attendance'), findsOneWidget);
    expect(find.text('Save Attendance'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('teachers can mark their scheduled first-period class', (
    tester,
  ) async {
    final teacher = (await tester.runAsync(
      () => database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ),
    ))!;
    final repository = DataRepository(database);
    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(repository: repository, user: teacher),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(find.text('First-period subject'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await tester.ensureVisible(find.text('Save Attendance'));
    await tester.tap(find.text('Save Attendance'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    final today = DateTime.now().toIso8601String().substring(0, 10);
    final classAttendance = await tester.runAsync(
      () => database.studentAttendanceInClass(
        teacher,
        grade: '6',
        section: 'A',
        date: today,
      ),
    );
    expect(
      classAttendance?.any((entry) => entry['status'] == 'Present'),
      isTrue,
    );
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('staff can mark teacher attendance', (tester) async {
    final advisor = (await tester.runAsync(
      () => database.authenticate(
        schoolCode: 'DEMO',
        username: 'fa_user',
        password: demoPassword,
      ),
    ))!;
    final repository = DataRepository(database);
    await tester.pumpWidget(
      MaterialApp(
        home: TeacherAttendanceScreen(repository: repository, user: advisor),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    expect(find.text('Teacher Attendance'), findsOneWidget);
    expect(find.text('teacher1'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Absent').last);
    await tester.pump();
    await tester.ensureVisible(find.text('Save Attendance'));
    await tester.tap(find.text('Save Attendance'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    final today = DateTime.now().toIso8601String().substring(0, 10);
    final saved = (await tester.runAsync(
      () => database.teacherAttendanceFor(advisor, date: today),
    ))!;
    expect(
      saved.singleWhere((entry) => entry['username'] == 'teacher1')['status'],
      'Absent',
    );
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWithTimeout(
    'teacher availability is editable by its owner and visible to FA',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final facultyAdvisor = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'fa_user',
        password: demoPassword,
      ))!;
      final slotId = await database.saveTeacherAvailability(
        teacher,
        day: 'Monday',
        startMinute: 480,
        endMinute: 600,
        note: 'Available before classes.',
      );
      final ownSlots = await database.teacherAvailabilityFor(teacher);
      expect(ownSlots.single['id'], slotId);
      expect(ownSlots.single['note'], 'Available before classes.');
      final reviewedSlots = await database.teacherAvailabilityFor(
        facultyAdvisor,
        teacherId: teacher.id,
      );
      expect(reviewedSlots.single['teacher_name'], teacher.name);
      await expectLater(
        database.saveTeacherAvailability(
          facultyAdvisor,
          day: 'Monday',
          startMinute: 600,
          endMinute: 660,
        ),
        throwsA(isA<StateError>()),
      );
      await database.deleteTeacherAvailability(teacher, slotId);
      expect(await database.teacherAvailabilityFor(teacher), isEmpty);
    },
  );

  testWithTimeout(
    'Faculty Advisor builds a conflict-checked class timetable',
    () async {
      final facultyAdvisor = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'fa_user',
        password: demoPassword,
      ))!;
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;

      await database.createAccount(
        admin,
        username: 'student7',
        name: 'Student in 7B',
        role: 'Student',
        password: 'Student123!',
        grade: '7',
        section: 'B',
      );
      await database.createAccount(
        admin,
        username: 'teacher2',
        name: 'Teacher Two',
        role: 'Teacher',
        password: 'Teacher123!',
        assignedGrades: '6-A,7-B',
      );
      final teacherTwo = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher2',
        password: 'Teacher123!',
      ))!;
      final teacherOne = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;

      await database.saveTimetableSettings(
        facultyAdvisor,
        startMinute: 480,
        periodDurationMinutes: 40,
        periodCount: 6,
        schoolDays: const [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
        ],
        breakName: 'Lunch',
        breakAfterPeriod: 4,
        breakDurationMinutes: 20,
      );
      await database.assignCourse(
        facultyAdvisor,
        grade: '6',
        section: 'A',
        subject: 'Demo Mathematics',
        teacherId: teacherTwo.id,
        weeklyPeriods: 5,
      );
      await database.assignCourse(
        facultyAdvisor,
        grade: '6',
        section: 'A',
        subject: 'Science',
        teacherId: teacherOne.id,
        weeklyPeriods: 4,
      );
      await database.assignCourse(
        facultyAdvisor,
        grade: '7',
        section: 'B',
        subject: 'Science',
        teacherId: teacherTwo.id,
        weeklyPeriods: 3,
      );
      final settings = await database.timetableSettingsFor(facultyAdvisor);
      final periods = settings['periods']! as List<Map<String, int>>;
      expect(settings['configured'], isTrue);
      expect(periods[0], {'period': 1, 'start': 480, 'end': 520});
      expect(periods[4], {'period': 5, 'start': 660, 'end': 700});

      await database.addTimetableEntry(
        facultyAdvisor,
        grade: '6',
        section: 'A',
        day: 'Tuesday',
        period: 2,
        subject: 'Demo Mathematics',
        teacherId: teacherTwo.id,
      );
      await expectLater(
        database.addTimetableEntry(
          facultyAdvisor,
          grade: '6',
          section: 'A',
          day: 'Tuesday',
          period: 2,
          subject: 'Science',
          teacherId: teacherOne.id,
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.addTimetableEntry(
          facultyAdvisor,
          grade: '7',
          section: 'B',
          day: 'Tuesday',
          period: 2,
          subject: 'Science',
          teacherId: teacherTwo.id,
        ),
        throwsA(isA<StateError>()),
      );

      expect(
        (await database.timetableFor(student))
            .any((entry) => entry['subject'] == 'Demo Mathematics'),
        isTrue,
      );
      expect(
        (await database.timetableFor(teacherTwo))
            .map((entry) => entry['subject']),
        ['Demo Mathematics'],
      );
      expect(
        (await database.coursesFor(student))
            .any((course) => course['subject'] == 'Demo Mathematics'),
        isTrue,
      );
    },
  );

  testWithTimeout(
    'Finance records scoped charges and partial payments',
    () async {
      final finance = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'finance_user',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final chargeId = await database.createFeeCharge(
        finance,
        studentUserId: student.id,
        title: 'Term tuition',
        amountMinor: 100000,
        dueDate: '2099-12-31',
        description: 'First term',
      );
      expect(
        (await database.feesFor(student))
            .any((charge) => charge['id'] == chargeId),
        isTrue,
      );
      await expectLater(
        database.addFeePayment(
          finance,
          chargeId: chargeId,
          amountMinor: 100001,
          paymentDate: _today(),
          method: 'Cash',
        ),
        throwsA(isA<ArgumentError>()),
      );
      await database.addFeePayment(
        finance,
        chargeId: chargeId,
        amountMinor: 25000,
        paymentDate: _today(),
        method: 'Cash',
        reference: 'RCPT-1',
      );
      final partial = (await database.feesFor(student))
          .singleWhere((charge) => charge['id'] == chargeId);
      expect(partial['paid_minor'], 25000);
      expect(partial['balance_minor'], 75000);
      expect(partial['status'], 'Unpaid');
      await database.addFeePayment(
        finance,
        chargeId: chargeId,
        amountMinor: 75000,
        paymentDate: _today(),
        method: 'Bank',
        reference: 'BANK-2',
      );
      final paid = (await database.feesFor(student))
          .singleWhere((charge) => charge['id'] == chargeId);
      expect(paid['paid_minor'], 100000);
      expect(paid['balance_minor'], 0);
      expect(paid['status'], 'Paid');
      final payments = await database.feePaymentsFor(student);
      expect(
        payments.where((payment) => payment['charge_id'] == chargeId),
        hasLength(2),
      );

      final overdueId = await database.createFeeCharge(
        finance,
        studentUserId: student.id,
        title: 'Past due activity fee',
        amountMinor: 5000,
        dueDate: '2000-01-01',
      );
      expect(
        (await database.feesFor(student))
            .singleWhere((charge) => charge['id'] == overdueId)['status'],
        'Overdue',
      );
      await expectLater(
        database.createFeeCharge(
          finance,
          studentUserId: 999999,
          title: 'Other school charge',
          amountMinor: 5000,
          dueDate: '2099-12-31',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.addFeePayment(
          student,
          chargeId: chargeId,
          amountMinor: 1,
          paymentDate: _today(),
          method: 'Cash',
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  testWithTimeout(
    'assignment workflow supports scoped file submissions and grading',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      await database.createAccount(
        admin,
        username: 'student7',
        name: 'Student in another class',
        role: 'Student',
        password: 'Student123!',
        grade: '7',
        section: 'B',
      );
      final otherStudent = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student7',
        password: 'Student123!',
      ))!;
      final assignmentId = await database.createAssignment(
        teacher,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        title: 'Geometry worksheet',
        description: 'Show your work.',
        dueDate: DateTime.now()
            .add(const Duration(days: 7))
            .toIso8601String()
            .substring(0, 10),
        totalMarks: 100,
      );

      final initial = (await database.assignmentsFor(student))
          .singleWhere((row) => row['id'] == assignmentId);
      expect(initial['my_submission_status'], isNull);
      final submissionId = await database.submitAssignment(
        student,
        assignmentId: assignmentId,
        content: 'My answers are attached.',
        fileName: 'answers.pdf',
        bytes: Uint8List.fromList('%PDF-test'.codeUnits),
      );
      final studentView = (await database.assignmentsFor(student))
          .singleWhere((row) => row['id'] == assignmentId);
      expect(studentView['my_submission_status'], 'Submitted');
      expect(studentView['my_submission_file_name'], 'answers.pdf');
      expect(
        await database.assignmentSubmissionPathFor(student, submissionId),
        isNotEmpty,
      );
      await expectLater(
        database.assignmentSubmissionPathFor(otherStudent, submissionId),
        throwsA(isA<StateError>()),
      );

      final submissions = await database.submissionsFor(teacher, assignmentId);
      expect(submissions, hasLength(1));
      expect(submissions.single['student_name'], student.name);
      await database.gradeSubmission(
        teacher,
        submissionId: submissionId,
        marksHundredths: 8750,
        feedback: 'Good work.',
      );
      final graded = (await database.assignmentsFor(student))
          .singleWhere((row) => row['id'] == assignmentId);
      expect(graded['my_submission_status'], 'Graded');
      expect(graded['my_marks_hundredths'], 8750);
      expect(graded['my_feedback'], 'Good work.');
      await expectLater(
        database.submitAssignment(
          student,
          assignmentId: assignmentId,
          content: 'Trying to change a graded submission.',
        ),
        throwsA(isA<StateError>()),
      );
      final textOnlyAssignmentId = await database.createAssignment(
        teacher,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        title: 'Short response',
        description: '',
        dueDate: DateTime.now()
            .add(const Duration(days: 7))
            .toIso8601String()
            .substring(0, 10),
      );
      await database.submitAssignment(
        student,
        assignmentId: textOnlyAssignmentId,
        content: 'A text-only response.',
      );
      expect(
        (await database.assignmentsFor(student)).singleWhere(
          (row) => row['id'] == textOnlyAssignmentId,
        )['my_submission_status'],
        'Submitted',
      );
    },
  );

  testWithTimeout(
    'homework supports scoped file submissions and preserves updates',
    () async {
      final teacher = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      await database.createAccount(
        admin,
        username: 'student7',
        name: 'Student in another class',
        role: 'Student',
        password: 'Student123!',
        grade: '7',
        section: 'B',
      );
      final otherStudent = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student7',
        password: 'Student123!',
      ))!;
      final homeworkId = await database.createHomework(
        teacher,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        title: 'Geometry practice',
        description: 'Complete the attached worksheet.',
        dueDate: DateTime.now()
            .add(const Duration(days: 7))
            .toIso8601String()
            .substring(0, 10),
      );
      final initial = (await database.homeworkFor(student))
          .singleWhere((row) => row['id'] == homeworkId);
      expect(initial['my_submission_status'], isNull);

      await database.submitHomework(
        student,
        homeworkId: homeworkId,
        content: '',
        fileName: 'homework.pdf',
        bytes: Uint8List.fromList('%PDF-homework'.codeUnits),
      );
      var studentHomework = (await database.homeworkFor(student))
          .singleWhere((row) => row['id'] == homeworkId);
      expect(studentHomework['my_submission_status'], 'Submitted');
      expect(studentHomework['my_submission_file_name'], 'homework.pdf');
      final submissions = await database.homeworkSubmissionsFor(
        teacher,
        homeworkId,
      );
      expect(submissions, hasLength(1));
      expect(submissions.single['student_name'], student.name);
      final submissionId = submissions.single['id']! as int;
      expect(
        await database.homeworkSubmissionPathFor(teacher, submissionId),
        isNotEmpty,
      );
      await expectLater(
        database.homeworkSubmissionPathFor(otherStudent, submissionId),
        throwsA(isA<StateError>()),
      );

      await database.submitHomework(
        student,
        homeworkId: homeworkId,
        content: 'Updated notes.',
      );
      studentHomework = (await database.homeworkFor(student))
          .singleWhere((row) => row['id'] == homeworkId);
      expect(studentHomework['my_submission_content'], 'Updated notes.');
      expect(studentHomework['my_submission_file_name'], 'homework.pdf');
    },
  );

  testWithTimeout(
    'library loans track availability, borrower access, returns and fines',
    () async {
      final admin = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      final student = (await database.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final bookId = await database.addLibraryBook(
        admin,
        title: 'Offline Library Test',
        author: 'SchoolSync',
        copies: 1,
      );
      final dueDate = DateTime.now()
          .add(const Duration(days: 14))
          .toIso8601String()
          .substring(0, 10);
      final issueId = await database.issueBook(
        admin,
        bookId: bookId,
        borrowerUserId: student.id,
        dueDate: dueDate,
      );

      expect(
        (await database.libraryBooksFor(admin)).single['available_copies'],
        0,
      );
      expect((await database.libraryIssuesFor(student)).single['id'], issueId);
      await expectLater(
        database.issueBook(
          admin,
          bookId: bookId,
          borrowerUserId: student.id,
          dueDate: dueDate,
        ),
        throwsA(isA<StateError>()),
      );

      await database.returnBook(admin, issueId, fineMinor: 125);
      final returned = (await database.libraryIssuesFor(student)).single;
      expect(returned['status'], 'Returned');
      expect(returned['fine_minor'], 125);
      expect(
        (await database.libraryBooksFor(admin)).single['available_copies'],
        1,
      );
      await expectLater(
        database.returnBook(admin, issueId),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        database.issueBook(
          student,
          bookId: bookId,
          borrowerUserId: student.id,
          dueDate: dueDate,
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  testWithTimeout('version 5 databases migrate to admissions, timetable, finance, courses, exams, and results', () async {
    final directory = await Directory.systemTemp.createTemp(
      'schoolsync-schema-migration-',
    );
    final path = p.join(directory.path, 'legacy.db');
    LocalDatabase? migrated;
    try {
      final oldStore = await LocalDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: path,
        documentsDirectory: p.join(directory.path, 'documents'),
        seedExtendedDemoData: false,
      );
      final admin = (await oldStore.authenticate(
        schoolCode: 'DEMO',
        username: 'admin',
        password: demoPassword,
      ))!;
      await oldStore.close();

      final legacyDatabase = await databaseFactoryFfi.openDatabase(path);
      await legacyDatabase.execute('DROP INDEX admissions_school_status');
      await legacyDatabase.execute('DROP TABLE admission_applications');
      await legacyDatabase.execute('DROP INDEX timetable_school_day_period');
      await legacyDatabase.execute('DROP TABLE timetable_entries');
      await legacyDatabase.execute('DROP TABLE timetable_settings');
      await legacyDatabase.execute('DROP INDEX fee_payments_charge');
      await legacyDatabase.execute('DROP INDEX fee_charges_school_student');
      await legacyDatabase.execute('DROP TABLE fee_payments');
      await legacyDatabase.execute('DROP TABLE fee_charges');
      await legacyDatabase.execute('DROP INDEX courses_school_teacher');
      await legacyDatabase.execute('DROP TABLE course_assignments');
      await legacyDatabase.execute('DROP INDEX exam_results_school_date');
      await legacyDatabase.execute('DROP INDEX exam_results_student');
      await legacyDatabase.execute('DROP TABLE exam_results');
      await legacyDatabase.execute('DROP INDEX exam_schedule_school_date');
      await legacyDatabase.execute('DROP TABLE exam_schedule');
      await legacyDatabase.execute(
        'ALTER TABLE homework_submissions DROP COLUMN file_path',
      );
      await legacyDatabase.execute(
        'ALTER TABLE homework_submissions DROP COLUMN file_name',
      );
      await legacyDatabase.execute('PRAGMA user_version = 5');
      await legacyDatabase.close();

      migrated = await LocalDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: path,
        documentsDirectory: p.join(directory.path, 'documents'),
        seedExtendedDemoData: false,
      );
      expect((await migrated.schoolsFor(admin)).length, 1);
      expect(await migrated.admissionsFor(admin), isEmpty);
      expect(
        (await migrated.timetableSettingsFor(admin))['configured'],
        isFalse,
      );
      expect(await migrated.coursesFor(admin), isEmpty);
      expect(await migrated.admissionIntakeOpenFor(admin), isFalse);
      await migrated.setAdmissionIntakeOpen(admin, isOpen: true);
      await migrated.createAdmission(
        admin,
        applicantName: 'Legacy database student',
        guardianName: 'Parent',
        appliedGrade: '6',
        appliedSection: 'A',
      );
      expect(await migrated.admissionsFor(admin), hasLength(1));
      final teacher = (await migrated.authenticate(
        schoolCode: 'DEMO',
        username: 'teacher1',
        password: demoPassword,
      ))!;
      final student = (await migrated.authenticate(
        schoolCode: 'DEMO',
        username: 'student1',
        password: demoPassword,
      ))!;
      final homeworkId = await migrated.createHomework(
        teacher,
        grade: '6',
        section: 'A',
        subject: 'Mathematics',
        title: 'Post-migration homework',
        description: '',
        dueDate: DateTime.now()
            .add(const Duration(days: 7))
            .toIso8601String()
            .substring(0, 10),
      );
      await migrated.submitHomework(
        student,
        homeworkId: homeworkId,
        content: '',
        fileName: 'migration.pdf',
        bytes: Uint8List.fromList('%PDF-migration'.codeUnits),
      );
      expect(
        (await migrated.homeworkFor(student)).single['my_submission_file_name'],
        'migration.pdf',
      );
    } finally {
      await migrated?.close();
      await directory.delete(recursive: true);
    }
  });
}

String _today() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}
