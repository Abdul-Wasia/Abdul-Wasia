import 'dart:typed_data';

import 'local_database.dart';
import 'api_service.dart';

class DataRepository {
  final LocalDatabase _db;
  final ApiService? _api;

  DataRepository(this._db, [this._api]);

  // =============================================================================
  // AUTH
  // =============================================================================

  Future<LocalUser?> login({
    required String schoolCode,
    required String username,
    required String password,
  }) async {
    try {
      final user = await _db.authenticate(
        schoolCode: schoolCode,
        username: username,
        password: password,
      );
      if (user != null) return user;
    } catch (_) {}

    if (_api != null) {
      try {
        final apiUser = await _api.login(
          schoolCode: schoolCode,
          username: username,
          password: password,
        );
        return LocalUser(
          id: apiUser.id,
          schoolId: apiUser.schoolId,
          schoolCode: apiUser.schoolCode,
          username: apiUser.username,
          name: apiUser.schoolName.isNotEmpty ? apiUser.schoolName : 'User',
          role: apiUser.userType,
          schoolName: apiUser.schoolName,
        );
      } catch (_) {}
    }
    return null;
  }

  Future<void> logout() async {
    await _api?.logout();
  }

  Future<void> changePassword(
    LocalUser user, {
    required String currentPassword,
    required String newPassword,
  }) async {
    await _db.changePassword(user, currentPassword, newPassword);
  }

  Future<void> resetForgottenPassword({
    required String schoolCode,
    required String username,
    required String newPassword,
  }) async {
    await _db.resetForgottenPassword(
      schoolCode: schoolCode,
      username: username,
      newPassword: newPassword,
    );
  }

  // =============================================================================
  // SCHOOLS
  // =============================================================================

  Future<List<Map<String, Object?>>> getSchools(LocalUser actor) async {
    return _db.schoolsFor(actor);
  }

  Future<Map<String, Object?>?> getSchoolOverview(LocalUser actor) async {
    final list = await _db.schoolOverviewFor(actor);
    return list.isNotEmpty ? list.first : null;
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
    return _db.createSchool(
      actor,
      name: name,
      code: code,
      adminUsername: adminUsername,
      adminName: adminName,
      adminPassword: adminPassword,
      subscriptionExpiresOn: subscriptionExpiresOn,
      address: address,
    );
  }

  Future<void> updateSchool(
    LocalUser actor, {
    required int schoolId,
    required String name,
    required String code,
    required String address,
  }) async {
    await _db.updateSchool(
      actor,
      schoolId: schoolId,
      name: name,
      code: code,
      address: address,
    );
  }

  Future<void> setSchoolActive(
    LocalUser actor, {
    required int schoolId,
    required bool active,
  }) async {
    await _db.setSchoolActive(actor, schoolId: schoolId, active: active);
  }

  Future<String> extendSchoolAccess(
    LocalUser actor, {
    required int schoolId,
    required int extensionDays,
  }) {
    return _db.extendSchoolAccess(
      actor,
      schoolId: schoolId,
      extensionDays: extensionDays,
    );
  }

  // =============================================================================
  // USERS
  // =============================================================================

  Future<List<Map<String, Object?>>> getUsers(
    LocalUser actor, {
    int? schoolId,
    String? role,
  }) async {
    return _db.usersFor(actor, schoolId: schoolId, role: role);
  }

  Future<void> updateAccount(
    LocalUser actor, {
    required int userId,
    required String name,
    String? newPassword,
  }) {
    return _db.updateAccount(
      actor,
      userId: userId,
      name: name,
      newPassword: newPassword,
    );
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
    await _db.createAccount(
      actor,
      username: username,
      name: name,
      role: role,
      password: password,
      schoolCode: schoolCode,
      grade: grade,
      section: section,
      rollNumber: rollNumber,
      subjects: subjects,
      assignedGrades: assignedGrades,
    );
  }

  Future<void> toggleUser(
    LocalUser actor, {
    required int userId,
    required bool active,
  }) async {
    await _db.setAccountActive(actor, userId: userId, active: active);
  }

  Future<void> resetUserPassword(
    LocalUser actor, {
    required int userId,
    required String newPassword,
  }) async {
    await _db.resetAccountPassword(
      actor,
      userId: userId,
      newPassword: newPassword,
    );
  }

  // =============================================================================
  // COURSES
  // =============================================================================

  Future<List<Map<String, Object?>>> getCourses(LocalUser actor) async {
    return _db.coursesFor(actor);
  }

  Future<void> assignCourse(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required int teacherId,
    required int weeklyPeriods,
  }) async {
    await _db.assignCourse(
      actor,
      grade: grade,
      section: section,
      subject: subject,
      teacherId: teacherId,
      weeklyPeriods: weeklyPeriods,
    );
  }

  Future<void> removeCourseAssignment(LocalUser actor, int assignmentId) async {
    await _db.removeCourseAssignment(actor, assignmentId);
  }

  Future<List<Map<String, String>>> getClasses(LocalUser actor) async {
    return _db.classesFor(actor);
  }

  // =============================================================================
  // ATTENDANCE
  // =============================================================================

  Future<List<Map<String, Object?>>> getStudentAttendance(
    LocalUser student,
  ) async {
    return _db.studentAttendanceFor(student);
  }

  Future<List<Map<String, Object?>>> getTeacherAttendance(
    LocalUser actor, {
    String? date,
  }) async {
    return _db.teacherAttendanceFor(actor, date: date);
  }

  Future<List<Map<String, Object?>>> getClassAttendance(
    LocalUser actor, {
    required String grade,
    required String section,
    String? date,
    String? subject,
  }) async {
    return _db.studentAttendanceInClass(
      actor,
      grade: grade,
      section: section,
      date: date,
      subject: subject,
    );
  }

  Future<List<Map<String, String>>> getAttendanceOverrideClasses(
    LocalUser actor, {
    required String date,
  }) async {
    return _db.attendanceOverrideClassesFor(actor, date: date);
  }

  Future<void> saveStudentAttendance(
    LocalUser actor, {
    required String grade,
    required String section,
    required String date,
    required Map<int, String> statuses,
    String subject = '',
  }) async {
    await _db.saveStudentAttendance(
      actor,
      grade: grade,
      section: section,
      date: date,
      statuses: statuses,
      subject: subject,
    );
  }

  Future<int> overrideStudentAttendance(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String date,
    required Map<int, String> statuses,
    required String reason,
  }) {
    return _db.overrideStudentAttendance(
      actor,
      grade: grade,
      section: section,
      subject: subject,
      date: date,
      statuses: statuses,
      reason: reason,
    );
  }

  Future<void> saveTeacherAttendance(
    LocalUser actor, {
    required String date,
    required Map<int, String> statuses,
  }) async {
    await _db.saveTeacherAttendance(actor, date: date, statuses: statuses);
  }

  Future<List<Map<String, Object?>>> getFirstPeriodCourses(
    LocalUser teacher,
  ) async {
    return _db.firstPeriodCoursesFor(teacher);
  }

  Future<List<Map<String, Object?>>> getStudentsInClass(
    LocalUser actor, {
    required String grade,
    required String section,
  }) async {
    return _db.studentsInClass(actor, grade: grade, section: section);
  }

  // =============================================================================
  // TIMETABLE
  // =============================================================================

  Future<Map<String, Object?>> getTimetableSettings(LocalUser actor) async {
    return _db.timetableSettingsFor(actor);
  }

  Future<List<Map<String, Object?>>> getTimetable(LocalUser actor) async {
    return _db.timetableFor(actor);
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
    await _db.saveTimetableSettings(
      actor,
      startMinute: startMinute,
      periodDurationMinutes: periodDurationMinutes,
      periodCount: periodCount,
      schoolDays: schoolDays,
      breakName: breakName,
      breakAfterPeriod: breakAfterPeriod,
      breakDurationMinutes: breakDurationMinutes,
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
    await _db.addTimetableEntry(
      actor,
      grade: grade,
      section: section,
      day: day,
      period: period,
      subject: subject,
      teacherId: teacherId,
      room: room,
    );
  }

  Future<void> deleteTimetableEntry(LocalUser actor, int entryId) async {
    await _db.deleteTimetableEntry(actor, entryId);
  }

  // =============================================================================
  // EXAM RESULTS / SCHEDULE
  // =============================================================================

  Future<List<Map<String, Object?>>> getExamResults(LocalUser actor) async {
    return _db.examResultsFor(actor);
  }

  Future<Map<String, dynamic>> getReportCard(int studentUserId) async {
    final row = await _db.getReportCard(studentUserId);
    if (row.isEmpty) return {};
    return row;
  }

  Future<List<Map<String, Object?>>> getExamSchedule(LocalUser actor) async {
    return _db.examsFor(actor);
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
    await _db.saveExamResults(
      actor,
      grade: grade,
      section: section,
      subject: subject,
      examType: examType,
      examDate: examDate,
      totalHundredths: totalHundredths,
      marksByStudent: marksByStudent,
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
    await _db.scheduleExam(
      actor,
      grade: grade,
      subject: subject,
      examType: examType,
      examDate: examDate,
      startMinute: startMinute,
      endMinute: endMinute,
      room: room,
    );
  }

  // =============================================================================
  // FEES
  // =============================================================================

  Future<List<Map<String, Object?>>> getFees(LocalUser actor) async {
    return _db.feesFor(actor);
  }

  Future<List<Map<String, Object?>>> getFeePayments(LocalUser actor) async {
    return _db.feePaymentsFor(actor);
  }

  Future<int> createFeeCharge(
    LocalUser actor, {
    required int studentUserId,
    required String title,
    required int amountMinor,
    required String dueDate,
    String description = '',
  }) async {
    return _db.createFeeCharge(
      actor,
      studentUserId: studentUserId,
      title: title,
      amountMinor: amountMinor,
      dueDate: dueDate,
      description: description,
    );
  }

  Future<void> addFeePayment(
    LocalUser actor, {
    required int chargeId,
    required int amountMinor,
    required String paymentDate,
    required String method,
    String reference = '',
  }) async {
    await _db.addFeePayment(
      actor,
      chargeId: chargeId,
      amountMinor: amountMinor,
      paymentDate: paymentDate,
      method: method,
      reference: reference,
    );
  }

  // =============================================================================
  // ADMISSIONS
  // =============================================================================

  Future<Map<String, Object?>?> lookupAdmissionStatus({
    required String reference,
    required String guardianPhone,
  }) async {
    return _db.admissionStatusLookup(
      reference: reference,
      guardianPhone: guardianPhone,
    );
  }

  Future<List<Map<String, Object?>>> getAdmissions(
    LocalUser actor, {
    String? status,
  }) async {
    return _db.admissionsFor(actor, status: status);
  }

  Future<bool> getAdmissionIntakeOpen(LocalUser viewer) async {
    return _db.admissionIntakeOpenFor(viewer);
  }

  Future<void> setAdmissionIntakeOpen(
    LocalUser actor, {
    required bool isOpen,
  }) async {
    await _db.setAdmissionIntakeOpen(actor, isOpen: isOpen);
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
    return _db.createAdmission(
      actor,
      applicantName: applicantName,
      guardianName: guardianName,
      appliedGrade: appliedGrade,
      appliedSection: appliedSection,
      guardianPhone: guardianPhone,
      dateOfBirth: dateOfBirth,
      gender: gender,
      address: address,
    );
  }

  Future<void> reviewAdmission(
    LocalUser actor, {
    required int applicationId,
    required String status,
    String note = '',
  }) async {
    await _db.reviewAdmission(
      actor,
      applicationId: applicationId,
      status: status,
      note: note,
    );
  }

  Future<int> enrollAdmission(
    LocalUser actor, {
    required int applicationId,
    required String username,
    required String password,
    required String rollNumber,
  }) async {
    return _db.enrollAdmission(
      actor,
      applicationId: applicationId,
      username: username,
      password: password,
      rollNumber: rollNumber,
    );
  }

  // =============================================================================
  // RECORDS (generic school_records)
  // =============================================================================

  Future<List<Map<String, Object?>>> getRecords(
    LocalUser actor,
    String type,
  ) async {
    return _db.recordsFor(actor, type);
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
    await _db.createRecord(
      actor,
      type: type,
      title: title,
      details: details,
      status: status,
      ownerUsername: ownerUsername,
      schoolCode: schoolCode,
      targetGrade: targetGrade,
      targetSection: targetSection,
    );
  }

  Future<void> updateRecord(
    LocalUser actor, {
    required int id,
    required String type,
    required String title,
    required String details,
    required String status,
  }) async {
    await _db.updateRecord(
      actor,
      id: id,
      type: type,
      title: title,
      details: details,
      status: status,
    );
  }

  Future<Map<String, int>> getDashboardStats(LocalUser actor) async {
    return _db.dashboardStats(actor);
  }

  // =============================================================================
  // DOCUMENTS
  // =============================================================================

  Future<List<Map<String, Object?>>> getDocuments(LocalUser viewer) async {
    return _db.documentsFor(viewer);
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
    return _db.saveDocument(
      actor,
      title: title,
      description: description,
      grade: grade,
      section: section,
      subject: subject,
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<String> getDocumentPath(LocalUser viewer, int documentId) async {
    return _db.documentPathFor(viewer, documentId);
  }

  // =============================================================================
  // ACADEMIC CATALOGS
  // =============================================================================

  Future<List<Map<String, Object?>>> getGrades(LocalUser actor) async {
    return _db.gradesFor(actor);
  }

  Future<void> createGrade(LocalUser actor, String name) async {
    await _db.createGrade(actor, name);
  }

  Future<List<Map<String, Object?>>> getSections(
    LocalUser actor, {
    String? gradeName,
  }) async {
    return _db.sectionsFor(actor, gradeName: gradeName);
  }

  Future<void> createSection(
    LocalUser actor, {
    required String gradeName,
    required String name,
    int capacity = 40,
  }) async {
    await _db.createSection(
      actor,
      gradeName: gradeName,
      name: name,
      capacity: capacity,
    );
  }

  Future<List<Map<String, Object?>>> getSubjects(
    LocalUser actor, {
    String? gradeName,
  }) async {
    return _db.subjectsFor(actor, gradeName: gradeName);
  }

  Future<void> createSubject(
    LocalUser actor, {
    required String gradeName,
    required String subjectName,
    String type = 'Theory',
    String description = '',
  }) async {
    await _db.createSubject(
      actor,
      gradeName: gradeName,
      subjectName: subjectName,
      type: type,
      description: description,
    );
  }

  // =============================================================================
  // ANNOUNCEMENTS, CALENDAR & NOTIFICATIONS
  // =============================================================================

  Future<List<Map<String, Object?>>> getAnnouncements(
    LocalUser viewer, {
    bool includeUnpublished = false,
  }) async {
    return _db.announcementsFor(viewer, includeUnpublished: includeUnpublished);
  }

  Future<void> createAnnouncement(
    LocalUser actor, {
    required String title,
    required String body,
    String priority = 'Normal',
    String audience = 'All',
    bool published = true,
  }) async {
    await _db.createAnnouncement(
      actor,
      title: title,
      body: body,
      priority: priority,
      audience: audience,
      published: published,
    );
  }

  Future<void> toggleAnnouncement(LocalUser actor, int id) async {
    await _db.toggleAnnouncement(actor, id);
  }

  Future<void> deleteAnnouncement(LocalUser actor, int id) async {
    await _db.deleteAnnouncement(actor, id);
  }

  Future<List<Map<String, Object?>>> getCalendarEvents(LocalUser viewer) async {
    return _db.eventsFor(viewer);
  }

  Future<void> createCalendarEvent(
    LocalUser actor, {
    required String title,
    required String description,
    required String eventDate,
    String? endDate,
    String eventType = 'Event',
  }) async {
    await _db.createEvent(
      actor,
      title: title,
      description: description,
      eventDate: eventDate,
      endDate: endDate,
      eventType: eventType,
    );
  }

  Future<void> deleteCalendarEvent(LocalUser actor, int id) async {
    await _db.deleteEvent(actor, id);
  }

  Future<List<Map<String, Object?>>> getNotifications(LocalUser viewer) async {
    return _db.notificationsFor(viewer);
  }

  Future<void> createNotification(
    LocalUser actor, {
    required String title,
    required String message,
    String type = 'General',
    int? targetUserId,
    String? link,
  }) async {
    await _db.createNotification(
      actor,
      title: title,
      message: message,
      type: type,
      targetUserId: targetUserId,
      link: link,
    );
  }

  Future<void> markNotificationRead(LocalUser viewer, int id) async {
    await _db.markNotificationRead(viewer, id);
  }

  Future<void> markAllNotificationsRead(LocalUser viewer) async {
    await _db.markAllNotificationsRead(viewer);
  }

  // =============================================================================
  // ASSIGNMENTS & HOMEWORK
  // =============================================================================

  Future<List<Map<String, Object?>>> getAssignments(LocalUser viewer) async {
    return _db.assignmentsFor(viewer);
  }

  Future<void> createAssignment(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String title,
    required String description,
    required String dueDate,
    int totalMarks = 100,
  }) async {
    await _db.createAssignment(
      actor,
      grade: grade,
      section: section,
      subject: subject,
      title: title,
      description: description,
      dueDate: dueDate,
      totalMarks: totalMarks,
    );
  }

  Future<void> deleteAssignment(LocalUser actor, int id) async {
    await _db.deleteAssignment(actor, id);
  }

  Future<List<Map<String, Object?>>> getSubmissions(
    LocalUser actor,
    int assignmentId,
  ) async {
    return _db.submissionsFor(actor, assignmentId);
  }

  Future<String> getAssignmentSubmissionPath(
    LocalUser viewer,
    int submissionId,
  ) async {
    return _db.assignmentSubmissionPathFor(viewer, submissionId);
  }

  Future<void> submitAssignment(
    LocalUser actor, {
    required int assignmentId,
    required String content,
    String? fileName,
    Uint8List? bytes,
  }) async {
    await _db.submitAssignment(
      actor,
      assignmentId: assignmentId,
      content: content,
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<void> gradeSubmission(
    LocalUser actor, {
    required int submissionId,
    required int marksHundredths,
    required String feedback,
  }) async {
    await _db.gradeSubmission(
      actor,
      submissionId: submissionId,
      marksHundredths: marksHundredths,
      feedback: feedback,
    );
  }

  Future<List<Map<String, Object?>>> getHomework(LocalUser viewer) async {
    return _db.homeworkFor(viewer);
  }

  Future<void> createHomework(
    LocalUser actor, {
    required String grade,
    required String section,
    required String subject,
    required String title,
    required String description,
    required String dueDate,
  }) async {
    await _db.createHomework(
      actor,
      grade: grade,
      section: section,
      subject: subject,
      title: title,
      description: description,
      dueDate: dueDate,
    );
  }

  Future<void> deleteHomework(LocalUser actor, int id) async {
    await _db.deleteHomework(actor, id);
  }

  Future<List<Map<String, Object?>>> getHomeworkSubmissions(
    LocalUser actor,
    int homeworkId,
  ) async {
    return _db.homeworkSubmissionsFor(actor, homeworkId);
  }

  Future<String> getHomeworkSubmissionPath(
    LocalUser viewer,
    int submissionId,
  ) async {
    return _db.homeworkSubmissionPathFor(viewer, submissionId);
  }

  Future<void> submitHomework(
    LocalUser actor, {
    required int homeworkId,
    required String content,
    String? fileName,
    Uint8List? bytes,
  }) async {
    await _db.submitHomework(
      actor,
      homeworkId: homeworkId,
      content: content,
      fileName: fileName,
      bytes: bytes,
    );
  }

  // =============================================================================
  // LEAVE
  // =============================================================================

  Future<List<Map<String, Object?>>> getLeaveRequests(LocalUser viewer) async {
    return _db.leaveRequestsFor(viewer);
  }

  Future<List<Map<String, Object?>>> getStudentLeaveRequests(
    LocalUser viewer,
  ) async {
    return _db.studentLeaveRequestsFor(viewer);
  }

  Future<void> createLeaveRequest(
    LocalUser actor, {
    required String leaveType,
    required String startDate,
    required String endDate,
    required String reason,
    String? attachmentName,
    String? attachmentPath,
  }) async {
    await _db.createLeaveRequest(
      actor,
      leaveType: leaveType,
      startDate: startDate,
      endDate: endDate,
      reason: reason,
      attachmentName: attachmentName,
      attachmentPath: attachmentPath,
    );
  }

  Future<void> reviewLeaveRequest(
    LocalUser actor,
    int id, {
    required String status,
    String note = '',
  }) async {
    await _db.reviewLeaveRequest(actor, id, status: status, note: note);
  }

  Future<void> cancelLeaveRequest(LocalUser actor, int id) async {
    await _db.cancelLeaveRequest(actor, id);
  }

  // =============================================================================
  // LIBRARY
  // =============================================================================

  Future<List<Map<String, Object?>>> getLibraryBooks(LocalUser viewer) async {
    return _db.libraryBooksFor(viewer);
  }

  Future<void> addLibraryBook(
    LocalUser actor, {
    required String title,
    String author = '',
    String isbn = '',
    String category = 'General',
    String shelf = '',
    int copies = 1,
  }) async {
    await _db.addLibraryBook(
      actor,
      title: title,
      author: author,
      isbn: isbn,
      category: category,
      shelf: shelf,
      copies: copies,
    );
  }

  Future<void> issueBook(
    LocalUser actor, {
    required int bookId,
    required int borrowerUserId,
    required String dueDate,
  }) async {
    await _db.issueBook(
      actor,
      bookId: bookId,
      borrowerUserId: borrowerUserId,
      dueDate: dueDate,
    );
  }

  Future<void> returnBook(
    LocalUser actor,
    int issueId, {
    int fineMinor = 0,
  }) async {
    await _db.returnBook(actor, issueId, fineMinor: fineMinor);
  }

  Future<List<Map<String, Object?>>> getLibraryIssues(LocalUser viewer) async {
    return _db.libraryIssuesFor(viewer);
  }

  // =============================================================================
  // PAYROLL
  // =============================================================================

  Future<List<Map<String, Object?>>> getPayrollProfiles(LocalUser actor) async {
    return _db.payrollProfilesFor(actor);
  }

  Future<void> setPayrollProfile(
    LocalUser actor, {
    required int teacherUserId,
    required int baseMinor,
    required int allowancesMinor,
    required int deductionsMinor,
  }) async {
    await _db.setPayrollProfile(
      actor,
      teacherUserId: teacherUserId,
      baseMinor: baseMinor,
      allowancesMinor: allowancesMinor,
      deductionsMinor: deductionsMinor,
    );
  }

  Future<Map<String, Object?>> getSchoolLeavePolicy(LocalUser actor) {
    return _db.schoolLeavePolicyFor(actor);
  }

  Future<void> saveSchoolLeavePolicy(
    LocalUser actor, {
    required int studentFaThresholdDays,
    required int permanentTeacherAnnualDays,
    required int contractTeacherAnnualDays,
  }) {
    return _db.saveSchoolLeavePolicy(
      actor,
      studentFaThresholdDays: studentFaThresholdDays,
      permanentTeacherAnnualDays: permanentTeacherAnnualDays,
      contractTeacherAnnualDays: contractTeacherAnnualDays,
    );
  }

  Future<List<Map<String, Object?>>> getPayrollRuns(LocalUser actor) async {
    return _db.payrollRunsFor(actor);
  }

  Future<void> runPayroll(LocalUser actor, {required String month}) async {
    await _db.runPayroll(actor, month: month);
  }

  Future<List<Map<String, Object?>>> getPayrollItems(
    LocalUser actor,
    int runId,
  ) async {
    return _db.payrollItemsFor(actor, runId);
  }

  Future<void> markPayrollPaid(LocalUser actor, int itemId) async {
    await _db.markPayrollPaid(actor, itemId);
  }

  // =============================================================================
  // CERTIFICATES, CONDUCT & DOCUMENT VERIFICATION
  // =============================================================================

  Future<List<Map<String, Object?>>> getCertificates(LocalUser viewer) async {
    return _db.certificatesFor(viewer);
  }

  Future<void> issueCertificate(
    LocalUser actor, {
    required int studentUserId,
    required String certificateType,
    String note = '',
  }) async {
    await _db.issueCertificate(
      actor,
      studentUserId: studentUserId,
      certificateType: certificateType,
      note: note,
    );
  }

  Future<void> markCertificateCollected(LocalUser actor, int id) async {
    await _db.markCertificateCollected(actor, id);
  }

  Future<Map<String, Object?>?> verifyCertificate(String serial) async {
    return _db.verifyCertificate(serial);
  }

  Future<List<Map<String, Object?>>> getConductLogs(
    LocalUser viewer, {
    int? studentUserId,
  }) async {
    return _db.conductLogsFor(viewer, studentUserId: studentUserId);
  }

  Future<void> addConductLog(
    LocalUser actor, {
    required int studentUserId,
    required String entryType,
    required String title,
    String details = '',
    String severity = 'Low',
  }) async {
    await _db.addConductLog(
      actor,
      studentUserId: studentUserId,
      entryType: entryType,
      title: title,
      details: details,
      severity: severity,
    );
  }

  Future<List<Map<String, Object?>>> getDocumentVerifications(
    LocalUser viewer,
  ) async {
    return _db.documentVerificationsFor(viewer);
  }

  Future<void> createDocumentVerification(
    LocalUser actor, {
    required int studentUserId,
    required String documentType,
  }) async {
    await _db.createDocumentVerification(
      actor,
      studentUserId: studentUserId,
      documentType: documentType,
    );
  }

  Future<void> reviewDocumentVerification(
    LocalUser actor, {
    required int id,
    required String status,
    String note = '',
  }) async {
    await _db.reviewDocumentVerification(
      actor,
      id: id,
      status: status,
      note: note,
    );
  }

  // =============================================================================
  // BOARD RESULTS & PARENT COMMUNICATION
  // =============================================================================

  Future<List<Map<String, Object?>>> getBoardBatches(LocalUser viewer) async {
    return _db.boardBatchesFor(viewer);
  }

  Future<void> createBoardBatch(
    LocalUser actor, {
    required String batchName,
    String examType = 'Final-Term',
    String grade = '',
  }) async {
    await _db.createBoardBatch(
      actor,
      batchName: batchName,
      examType: examType,
      grade: grade,
    );
  }

  Future<List<Map<String, Object?>>> getBoardEntries(
    LocalUser actor,
    int batchId,
  ) async {
    return _db.boardEntriesFor(actor, batchId);
  }

  Future<void> saveBoardEntry(
    LocalUser actor, {
    required int batchId,
    required int studentUserId,
    required String subject,
    required int marksHundredths,
    required int totalHundredths,
  }) async {
    await _db.saveBoardEntry(
      actor,
      batchId: batchId,
      studentUserId: studentUserId,
      subject: subject,
      marksHundredths: marksHundredths,
      totalHundredths: totalHundredths,
    );
  }

  Future<void> publishBoardBatch(LocalUser actor, int batchId) async {
    await _db.publishBoardBatch(actor, batchId);
  }

  Future<List<Map<String, Object?>>> getParentLogs(LocalUser viewer) async {
    return _db.parentLogsFor(viewer);
  }

  Future<void> logParentMessage(
    LocalUser actor, {
    required int studentUserId,
    required String channel,
    required String templateType,
    required String message,
  }) async {
    await _db.logParentMessage(
      actor,
      studentUserId: studentUserId,
      channel: channel,
      templateType: templateType,
      message: message,
    );
  }

  Future<void> setWhatsappConsent(
    LocalUser actor, {
    required int studentUserId,
    required bool consented,
  }) async {
    await _db.setWhatsappConsent(
      actor,
      studentUserId: studentUserId,
      consented: consented,
    );
  }

  Future<bool> whatsappConsentFor(LocalUser actor, int studentUserId) async {
    return _db.whatsappConsentFor(actor, studentUserId);
  }

  // =============================================================================
  // ACTIVITY, AVAILABILITY, FEE STRUCTURES & ANALYTICS
  // =============================================================================

  Future<List<Map<String, Object?>>> getActivityLog(
    LocalUser viewer, {
    int limit = 200,
  }) async {
    return _db.activityLogFor(viewer, limit: limit);
  }

  Future<List<Map<String, Object?>>> getTeacherAvailability(
    LocalUser viewer, {
    int? teacherId,
  }) async {
    return _db.teacherAvailabilityFor(viewer, teacherId: teacherId);
  }

  Future<void> saveTeacherAvailability(
    LocalUser actor, {
    required String day,
    required int startMinute,
    required int endMinute,
    String note = '',
  }) async {
    await _db.saveTeacherAvailability(
      actor,
      day: day,
      startMinute: startMinute,
      endMinute: endMinute,
      note: note,
    );
  }

  Future<void> deleteTeacherAvailability(LocalUser actor, int id) async {
    await _db.deleteTeacherAvailability(actor, id);
  }

  Future<List<Map<String, Object?>>> getFeeStructures(LocalUser actor) async {
    return _db.feeStructuresFor(actor);
  }

  Future<void> createFeeStructure(
    LocalUser actor, {
    required String grade,
    required String title,
    required int amountMinor,
    String description = '',
  }) async {
    await _db.createFeeStructure(
      actor,
      grade: grade,
      title: title,
      amountMinor: amountMinor,
      description: description,
    );
  }

  Future<void> deleteFeeStructure(LocalUser actor, int id) async {
    await _db.deleteFeeStructure(actor, id);
  }

  Future<List<Map<String, Object?>>> getClassAnalytics(
    LocalUser actor, {
    required String grade,
    required String section,
  }) async {
    return _db.classAnalyticsFor(actor, grade: grade, section: section);
  }

  Future<List<Map<String, Object?>>> getPreviousRecords(
    LocalUser viewer, {
    int? studentUserId,
  }) async {
    return _db.previousRecordsFor(viewer, studentUserId: studentUserId);
  }

  Future<void> addPreviousRecord(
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
    await _db.addPreviousRecord(
      actor,
      studentUserId: studentUserId,
      previousSchool: previousSchool,
      previousGrade: previousGrade,
      academicYear: academicYear,
      recordType: recordType,
      subjectName: subjectName,
      title: title,
      recordDate: recordDate,
      details: details,
      marksHundredths: marksHundredths,
      totalMarksHundredths: totalMarksHundredths,
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<void> deletePreviousRecord(LocalUser actor, int id) async {
    await _db.deletePreviousRecord(actor, id);
  }

  // =============================================================================
  // STUDENT / TEACHER ACCOUNTS
  // =============================================================================

  Future<List<Map<String, Object?>>> getStudentAccounts(
    LocalUser actor, {
    int? schoolId,
  }) async {
    return _db.studentAccounts(actor, schoolId: schoolId);
  }

  Future<List<Map<String, Object?>>> getTeacherAccounts(LocalUser actor) async {
    return _db.teacherAccounts(actor);
  }

  Future<void> close() => _db.close();
}
