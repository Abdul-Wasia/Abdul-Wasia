import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class SessionStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class SecureSessionStore implements SessionStore {
  SecureSessionStore(this.origin);
  final String origin;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  String get _key => 'schoolsync.session.${Uri.encodeComponent(origin)}';
  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  @override
  Future<void> delete() => _storage.delete(key: _key);
}

class ApiUser {
  const ApiUser({
    required this.id,
    required this.username,
    required this.userType,
    required this.schoolName,
    required this.schoolCode,
    required this.schoolId,
    required this.email,
    required this.availableRoles,
    required this.isSuperAdmin,
    required this.dashboardRoute,
  });

  final int id;
  final String username;
  final String userType;
  final String schoolName;
  final String schoolCode;
  final int? schoolId;
  final String email;
  final List<String> availableRoles;
  final bool isSuperAdmin;
  final String? dashboardRoute;

  factory ApiUser.fromJson(Map<String, dynamic> json) {
    return ApiUser(
      id: json['user_id'] as int,
      username: json['username'] as String? ?? '',
      userType: json['user_type'] as String? ?? '',
      schoolName: json['school_name'] as String? ?? '',
      schoolCode: json['school_code'] as String? ?? '',
      schoolId: json['school_id'] as int?,
      email: json['email'] as String? ?? '',
      availableRoles:
          (json['available_roles'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
      isSuperAdmin: json['is_super_admin'] as bool? ?? false,
      dashboardRoute: json['dashboard_route'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': id,
      'username': username,
      'user_type': userType,
      'school_name': schoolName,
      'school_code': schoolCode,
      'school_id': schoolId,
      'email': email,
      'available_roles': availableRoles,
      'is_super_admin': isSuperAdmin,
      'dashboard_route': dashboardRoute,
    };
  }
}

class ApiSchool {
  const ApiSchool({
    required this.id,
    required this.code,
    required this.name,
    required this.address,
    required this.status,
    required this.userCount,
    required this.studentCount,
    required this.teacherCount,
  });

  final int id;
  final String code;
  final String name;
  final String address;
  final String status;
  final int userCount;
  final int studentCount;
  final int teacherCount;

  factory ApiSchool.fromJson(Map<String, dynamic> json) {
    return ApiSchool(
      id: json['id'] as int,
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: json['address'] as String? ?? '',
      status: json['status'] as String? ?? '',
      userCount: (json['user_count'] as num?)?.toInt() ?? 0,
      studentCount: (json['student_count'] as num?)?.toInt() ?? 0,
      teacherCount: (json['teacher_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ApiUserAccount {
  const ApiUserAccount({
    required this.id,
    required this.username,
    required this.userType,
    required this.email,
    required this.phone,
    required this.isActive,
    required this.fullName,
    required this.createdAt,
  });

  final int id;
  final String username;
  final String userType;
  final String? email;
  final String? phone;
  final bool isActive;
  final String fullName;
  final String? createdAt;

  factory ApiUserAccount.fromJson(Map<String, dynamic> json) {
    return ApiUserAccount(
      id: json['id'] as int,
      username: json['username'] as String? ?? '',
      userType: json['user_type'] as String? ?? '',
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      fullName: json['full_name'] as String? ?? '',
      createdAt: json['created_at'] as String?,
    );
  }
}

class ApiGrade {
  const ApiGrade({
    required this.id,
    required this.name,
    required this.sectionCount,
  });

  final int id;
  final String name;
  final int sectionCount;

  factory ApiGrade.fromJson(Map<String, dynamic> json) {
    return ApiGrade(
      id: json['id'] as int,
      name: json['name'] as String? ?? '',
      sectionCount: (json['section_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ApiSection {
  const ApiSection({
    required this.id,
    required this.name,
    required this.gradeId,
    required this.gradeName,
  });

  final int id;
  final String name;
  final int gradeId;
  final String gradeName;

  factory ApiSection.fromJson(Map<String, dynamic> json) {
    return ApiSection(
      id: json['id'] as int,
      name: json['name'] as String? ?? '',
      gradeId: json['grade_id'] as int,
      gradeName: json['grade_name'] as String? ?? '',
    );
  }
}

class ApiSubject {
  const ApiSubject({
    required this.id,
    required this.subjectName,
    required this.type,
    required this.description,
    required this.gradeId,
    required this.gradeName,
  });

  final int id;
  final String subjectName;
  final String type;
  final String description;
  final int gradeId;
  final String gradeName;

  factory ApiSubject.fromJson(Map<String, dynamic> json) {
    return ApiSubject(
      id: json['id'] as int,
      subjectName: json['subject_name'] as String? ?? '',
      type: json['type'] as String? ?? 'Theory',
      description: json['description'] as String? ?? '',
      gradeId: json['grade_id'] as int,
      gradeName: json['grade_name'] as String? ?? '',
    );
  }
}

class ApiCourse {
  const ApiCourse({
    required this.id,
    required this.grade,
    required this.section,
    required this.subject,
    required this.teacherUserId,
    required this.weeklyPeriods,
    required this.teacherName,
  });

  final int id;
  final String grade;
  final String section;
  final String subject;
  final int teacherUserId;
  final int weeklyPeriods;
  final String teacherName;

  factory ApiCourse.fromJson(Map<String, dynamic> json) {
    return ApiCourse(
      id: json['id'] as int,
      grade: json['grade'] as String? ?? '',
      section: json['section'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      teacherUserId: json['teacher_user_id'] as int,
      weeklyPeriods: (json['weekly_periods'] as num?)?.toInt() ?? 1,
      teacherName: json['teacher_name'] as String? ?? '',
    );
  }
}

class ApiAttendanceEntry {
  const ApiAttendanceEntry({
    required this.id,
    required this.studentUserId,
    required this.grade,
    required this.section,
    required this.attendanceDate,
    required this.subject,
    required this.status,
    required this.markedByUserId,
    required this.studentName,
    required this.rollNumber,
  });

  final int id;
  final int studentUserId;
  final String grade;
  final String section;
  final String attendanceDate;
  final String subject;
  final String status;
  final int markedByUserId;
  final String studentName;
  final String rollNumber;

  factory ApiAttendanceEntry.fromJson(Map<String, dynamic> json) {
    return ApiAttendanceEntry(
      id: json['id'] as int,
      studentUserId: json['student_user_id'] as int,
      grade: json['grade'] as String? ?? '',
      section: json['section'] as String? ?? '',
      attendanceDate: json['attendance_date'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      status: json['status'] as String? ?? '',
      markedByUserId: json['marked_by_user_id'] as int,
      studentName: json['student_name'] as String? ?? '',
      rollNumber: json['roll_number'] as String? ?? '',
    );
  }
}

class ApiTimetableEntry {
  const ApiTimetableEntry({
    required this.id,
    required this.grade,
    required this.section,
    required this.day,
    required this.period,
    required this.subject,
    required this.teacherUserId,
    required this.room,
    required this.teacherName,
  });

  final int id;
  final String grade;
  final String section;
  final String day;
  final int period;
  final String subject;
  final int teacherUserId;
  final String room;
  final String teacherName;

  factory ApiTimetableEntry.fromJson(Map<String, dynamic> json) {
    return ApiTimetableEntry(
      id: json['id'] as int,
      grade: json['grade'] as String? ?? '',
      section: json['section'] as String? ?? '',
      day: json['day'] as String? ?? '',
      period: json['period'] as int,
      subject: json['subject'] as String? ?? '',
      teacherUserId: json['teacher_user_id'] as int,
      room: json['room'] as String? ?? '',
      teacherName: json['teacher_name'] as String? ?? '',
    );
  }
}

class ApiExamResult {
  const ApiExamResult({
    required this.id,
    required this.studentUserId,
    required this.grade,
    required this.section,
    required this.subject,
    required this.examType,
    required this.examDate,
    required this.marksHundredths,
    required this.totalHundredths,
    required this.studentUsername,
    required this.studentName,
  });

  final int id;
  final int studentUserId;
  final String grade;
  final String section;
  final String subject;
  final String examType;
  final String examDate;
  final int marksHundredths;
  final int totalHundredths;
  final String studentUsername;
  final String studentName;

  factory ApiExamResult.fromJson(Map<String, dynamic> json) {
    return ApiExamResult(
      id: json['id'] as int,
      studentUserId: json['student_user_id'] as int,
      grade: json['grade'] as String? ?? '',
      section: json['section'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      examType: json['exam_type'] as String? ?? '',
      examDate: json['exam_date'] as String? ?? '',
      marksHundredths: (json['marks_hundredths'] as num?)?.toInt() ?? 0,
      totalHundredths: (json['total_hundredths'] as num?)?.toInt() ?? 0,
      studentUsername: json['student_username'] as String? ?? '',
      studentName: json['student_name'] as String? ?? '',
    );
  }
}

class ApiExamSchedule {
  const ApiExamSchedule({
    required this.id,
    required this.grade,
    required this.subject,
    required this.examType,
    required this.examDate,
    required this.startMinute,
    required this.endMinute,
    required this.room,
  });

  final int id;
  final String grade;
  final String subject;
  final String examType;
  final String examDate;
  final int? startMinute;
  final int? endMinute;
  final String room;

  factory ApiExamSchedule.fromJson(Map<String, dynamic> json) {
    return ApiExamSchedule(
      id: json['id'] as int,
      grade: json['grade'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      examType: json['exam_type'] as String? ?? '',
      examDate: json['exam_date'] as String? ?? '',
      startMinute: json['start_minute'] as int?,
      endMinute: json['end_minute'] as int?,
      room: json['room'] as String? ?? '',
    );
  }
}

class ApiFeeCharge {
  const ApiFeeCharge({
    required this.id,
    required this.studentUserId,
    required this.title,
    required this.description,
    required this.amountMinor,
    required this.dueDate,
    required this.paidMinor,
    required this.studentName,
  });

  final int id;
  final int studentUserId;
  final String title;
  final String description;
  final int amountMinor;
  final String dueDate;
  final int paidMinor;
  final String studentName;

  factory ApiFeeCharge.fromJson(Map<String, dynamic> json) {
    return ApiFeeCharge(
      id: json['id'] as int,
      studentUserId: json['student_user_id'] as int,
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      amountMinor: (json['amount_minor'] as num?)?.toInt() ?? 0,
      dueDate: json['due_date'] as String? ?? '',
      paidMinor: (json['paid_minor'] as num?)?.toInt() ?? 0,
      studentName: json['student_name'] as String? ?? '',
    );
  }
}

class ApiNotification {
  const ApiNotification({
    required this.id,
    required this.message,
    required this.type,
    required this.link,
    required this.isRead,
    required this.createdAt,
  });

  final int id;
  final String message;
  final String type;
  final String? link;
  final bool isRead;
  final String createdAt;

  factory ApiNotification.fromJson(Map<String, dynamic> json) {
    return ApiNotification(
      id: json['id'] as int,
      message: json['message'] as String? ?? '',
      type: json['type'] as String? ?? '',
      link: json['link'] as String?,
      isRead: json['is_read'] as bool? ?? false,
      createdAt: json['created_at'] as String? ?? '',
    );
  }
}

class ApiAdmission {
  const ApiAdmission({
    required this.id,
    required this.applicationRef,
    required this.applicantName,
    required this.guardianName,
    required this.appliedGrade,
    required this.appliedSection,
    required this.status,
    required this.reviewNote,
    required this.studentUsername,
  });

  final int id;
  final String applicationRef;
  final String applicantName;
  final String guardianName;
  final String appliedGrade;
  final String appliedSection;
  final String status;
  final String reviewNote;
  final String? studentUsername;

  factory ApiAdmission.fromJson(Map<String, dynamic> json) {
    return ApiAdmission(
      id: json['id'] as int,
      applicationRef: json['application_ref'] as String? ?? '',
      applicantName: json['applicant_name'] as String? ?? '',
      guardianName: json['guardian_name'] as String? ?? '',
      appliedGrade: json['applied_grade'] as String? ?? '',
      appliedSection: json['applied_section'] as String? ?? '',
      status: json['status'] as String? ?? '',
      reviewNote: json['review_note'] as String? ?? '',
      studentUsername: json['student_username'] as String?,
    );
  }
}

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, [this.statusCode]);
  @override
  String toString() => message;
}

class ApiService {
  static const String _baseUrl = String.fromEnvironment(
    'SCHOOLSYNC_API_BASE_URL',
    defaultValue: 'https://schoolsync-h8buakh5asdpawf5.indiasouthcentral-01.azurewebsites.net',
  );

  final http.Client _client;
  String? _sessionCookie;
  String? _csrfToken;
  final String _origin;
  final SessionStore _store;
  int _sessionGeneration = 0;
  void Function()? onSessionExpired;
  final Duration _timeout = const Duration(seconds: 30);

  ApiService({
    http.Client? client,
    String baseUrl = _baseUrl,
    SessionStore? store,
  }) : _client = client ?? http.Client(),
       _origin = baseUrl.replaceFirst(RegExp(r'/$'), ''),
       _store = store ?? SecureSessionStore(baseUrl) {
    final uri = Uri.parse(_origin);
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw ArgumentError('SchoolSync requires an HTTPS server origin.');
    }
  }

  String get baseUrl => _origin;
  String? get sessionCookie => _sessionCookie;

  Map<String, String> get _headers {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (_sessionCookie != null) {
      headers['Cookie'] = _sessionCookie!;
    }
    if (_csrfToken != null) headers['X-CSRFToken'] = _csrfToken!;
    return headers;
  }

  Future<void> _captureCookie(http.Response response) async {
    final cookie = response.headers['set-cookie'];
    if (cookie != null && cookie.isNotEmpty) {
      final sessionPart =
          RegExp(r'(?:^|,\s*)session=([^; ,]*)')
              .firstMatch(cookie)
              ?.group(0)
              ?.replaceFirst(RegExp(r'^,\s*'), '') ??
          '';
      if (sessionPart.isNotEmpty) {
        _sessionCookie = sessionPart;
      }
    }
    _csrfToken = response.headers['x-csrftoken'] ?? _csrfToken;
    if (_sessionCookie != null) {
      await _store.write(
        jsonEncode({'cookie': _sessionCookie, 'csrf': _csrfToken}),
      );
    }
  }

  Future<void> clearSession() async {
    invalidatePendingRequests();
    _sessionCookie = null;
    _csrfToken = null;
    await _store.delete();
  }

  /// Late responses from a prior account/role must never restore its cookie.
  void invalidatePendingRequests() => _sessionGeneration++;

  Future<void> restoreSession() async {
    final saved = await _store.read();
    if (saved == null) return;
    try {
      final data = jsonDecode(saved);
      if (data is! Map<String, dynamic> ||
          data['cookie'] is! String ||
          (data['csrf'] != null && data['csrf'] is! String) ||
          !RegExp(r'^session=[A-Za-z0-9._-]*$')
              .hasMatch(data['cookie'] as String)) {
        throw const FormatException('Invalid stored session');
      }
      _sessionCookie = data['cookie'] as String;
      _csrfToken = data['csrf'] as String?;
    } on FormatException {
      await clearSession();
    }
  }

  Future<void> _bootstrap() async {
    if (_csrfToken != null) return;
    final response = await _get('/api/auth/session');
    if (response.statusCode == 404) {
      throw ApiException(
        'The mobile API is not deployed on this school server. Contact your school administrator.',
        404,
      );
    }
    await _ensureSuccess(response);
    _csrfToken = _decodeJson(response)['csrf_token'] as String?;
    if (_csrfToken == null) {
      throw ApiException('Server does not support secure mobile sessions.');
    }
  }

  Uri _uri(String path, Map<String, String>? query) {
    if (!path.startsWith('/') ||
        path.startsWith('//') ||
        path.contains('://')) {
      throw ArgumentError('A server-relative path is required.');
    }
    return Uri.parse('$_origin$path').replace(queryParameters: query);
  }

  Future<http.Response> _send(http.BaseRequest request) async {
    final generation = _sessionGeneration;
    request.followRedirects = false;
    try {
      final response = await (() async => http.Response.fromStream(
        await _client.send(request),
      ))().timeout(_timeout);
      if (generation != _sessionGeneration) {
        throw ApiException('Your workspace changed. Reload this screen.', 409);
      }
      await _captureCookie(response);
      if (response.statusCode == 401) {
        await clearSession();
        onSessionExpired?.call();
      }
      return response;
    } on TimeoutException {
      throw ApiException(
        'The school server timed out. Refresh before retrying a write.',
        408,
      );
    } on http.ClientException {
      throw ApiException(
        'Unable to reach the school server. Check your connection.',
        0,
      );
    }
  }

  Future<http.Response> _get(
    String path, {
    Map<String, String>? queryParams,
  }) async {
    return _send(
      http.Request('GET', _uri(path, queryParams))..headers.addAll(_headers),
    );
  }

  Future<http.Response> _post(
    String path, {
    Object? body,
    Map<String, String>? queryParams,
  }) async {
    await _bootstrap();
    return _send(
      http.Request('POST', _uri(path, queryParams))
        ..headers.addAll({..._headers, 'Content-Type': 'application/json'})
        ..body = body != null ? jsonEncode(body) : '{}',
    );
  }

  static Map<String, dynamic> _decodeJson(http.Response response) {
    if (response.body.isEmpty) return {};
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      /* An Azure/Flask error page is not a JSON response. */
    }
    throw ApiException(
      'The server returned an unexpected response. Check backend deployment.',
      response.statusCode,
    );
  }

  static List<dynamic> _decodeJsonList(http.Response response) {
    if (response.body.isEmpty) return [];
    return jsonDecode(response.body) as List<dynamic>;
  }

  Future<void> _ensureSuccess(http.Response response) async {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    if (response.statusCode >= 300 && response.statusCode < 400) {
      await clearSession();
      onSessionExpired?.call();
      throw ApiException(
        'Server redirected the API request. Please sign in again.',
        401,
      );
    }
    Map<String, dynamic> data;
    try {
      data = _decodeJson(response);
    } on ApiException {
      data = {};
    }
    throw ApiException(
      (data['message'] ??
              data['error'] ??
              'Request failed (${response.statusCode}).')
          .toString(),
      response.statusCode,
    );
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    final response = await _get(path, queryParams: query);
    await _ensureSuccess(response);
    return _decodeJson(response);
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _post(path, body: body);
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    if (data['success'] == false) {
      throw ApiException(
        (data['error'] ?? data['reply'] ?? 'Operation failed.').toString(),
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> upload(
    String path,
    Map<String, dynamic> fields,
    Map<String, ({String name, Uint8List bytes})> files,
  ) async {
    await _bootstrap();
    final request = http.MultipartRequest('POST', _uri(path, null));
    request.headers.addAll(_headers..remove('Content-Type'));
    // MultipartRequest stores a single value per field. Preserve array fields
    // through the API's explicitly supported JSON envelope instead of turning
    // them into a Dart list's display string.
    request.fields['payload'] = jsonEncode(fields);
    for (final entry in files.entries) {
      request.files.add(
        http.MultipartFile.fromBytes(
          entry.key,
          entry.value.bytes,
          filename: entry.value.name,
        ),
      );
    }
    final response = await _send(request);
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    if (data['success'] == false) {
      throw ApiException((data['error'] ?? 'Upload failed.').toString());
    }
    return data;
  }

  Future<({Uint8List bytes, String? fileName})> download(
    String path,
    Map<String, String> query,
  ) async {
    final response = await _get(path, queryParams: query);
    await _ensureSuccess(response);
    if (response.headers['content-type']?.contains('json') == true ||
        response.headers['content-type']?.contains('text/html') == true) {
      throw ApiException('The document is unavailable for your account.');
    }
    final disposition = response.headers['content-disposition'] ?? '';
    final rawName = RegExp(r'''filename="?([^";]+)''')
        .firstMatch(disposition)
        ?.group(1);
    final safeName = rawName
        ?.split(RegExp(r'[/\\]'))
        .last
        .replaceAll(RegExp(r'[^a-zA-Z0-9_. -]'), '_');
    return (bytes: response.bodyBytes, fileName: safeName);
  }

  void dispose() => _client.close();

  // =============================================================================
  // AUTH
  // =============================================================================

  Future<ApiUser> login({
    required String schoolCode,
    required String username,
    required String password,
  }) async {
    final response = await _post(
      '/api/auth/login',
      body: {
        'school_code': schoolCode,
        'username': username,
        'password': password,
      },
    );
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    if (data['success'] == true) {
      return ApiUser.fromJson(data);
    }
    throw ApiException(data['error'] ?? 'Login failed.');
  }

  Future<Map<String, dynamic>> userInfo() async {
    final response = await _get('/api/auth/user_info');
    await _ensureSuccess(response);
    return _decodeJson(response);
  }

  Future<void> logout() async {
    try {
      await _post('/api/auth/logout');
    } finally {
      await clearSession();
    }
  }

  // =============================================================================
  // SCHOOLS
  // =============================================================================

  Future<List<ApiSchool>> getSchools() async {
    final response = await _get('/api/schools');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiSchool.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ApiSchool> getSchool(int schoolId) async {
    final response = await _get('/api/schools/$schoolId');
    await _ensureSuccess(response);
    return ApiSchool.fromJson(_decodeJson(response));
  }

  Future<ApiSchool> createSchool({
    required String name,
    required String code,
    String address = '',
    String? subscriptionExpiresOn,
  }) async {
    final response = await _post(
      '/api/schools',
      body: {
        'name': name,
        'code': code,
        'address': address,
        'subscription_expires_on': subscriptionExpiresOn,
      },
    );
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    return ApiSchool.fromJson(data);
  }

  Future<void> toggleSchool(int schoolId) async {
    final response = await _post('/api/schools/$schoolId/toggle');
    await _ensureSuccess(response);
  }

  // =============================================================================
  // USERS
  // =============================================================================

  Future<List<ApiUserAccount>> getUsers({String? role}) async {
    final response = await _get(
      '/api/users',
      queryParams: role != null ? {'role': role} : null,
    );
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiUserAccount.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ApiUserAccount> createUser({
    required String username,
    required String password,
    required String userType,
    required String name,
    String? email,
    String? phone,
    int? sectionId,
    String? rollNumber,
    String? subject,
    String? qualification,
    String? hireDate,
  }) async {
    final response = await _post(
      '/api/users',
      body: {
        'username': username,
        'password': password,
        'user_type': userType,
        'name': name,
        'email': email,
        'phone': phone,
        'section_id': sectionId,
        'roll_number': rollNumber,
        'subject': subject,
        'qualification': qualification,
        'hire_date': hireDate,
      },
    );
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    return ApiUserAccount.fromJson(data);
  }

  Future<void> updateUserRoles(int userId, List<String> roles) async {
    final response = await _post(
      '/api/users/$userId/roles',
      body: {'roles': roles},
    );
    await _ensureSuccess(response);
  }

  Future<void> toggleUser(int userId) async {
    final response = await _post('/api/users/$userId/toggle');
    await _ensureSuccess(response);
  }

  Future<void> resetUserPassword(int userId, String newPassword) async {
    final response = await _post(
      '/api/users/$userId/reset-password',
      body: {'new_password': newPassword},
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // GRADES
  // =============================================================================

  Future<List<ApiGrade>> getGrades() async {
    final response = await _get('/api/grades');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiGrade.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createGrade(String name) async {
    final response = await _post('/api/grades', body: {'name': name});
    await _ensureSuccess(response);
  }

  // =============================================================================
  // SECTIONS
  // =============================================================================

  Future<List<ApiSection>> getSections(int gradeId) async {
    final response = await _get('/api/sections/$gradeId');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiSection.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createSection(
    int gradeId,
    String name, {
    int capacity = 40,
  }) async {
    final response = await _post(
      '/api/sections',
      body: {'grade_id': gradeId, 'name': name, 'capacity': capacity},
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // SUBJECTS
  // =============================================================================

  Future<List<ApiSubject>> getSubjects(int gradeId) async {
    final response = await _get('/api/subjects/$gradeId');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiSubject.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createSubject({
    required String subjectName,
    required int gradeId,
    String type = 'Theory',
    String description = '',
  }) async {
    final response = await _post(
      '/api/subjects',
      body: {
        'subject_name': subjectName,
        'grade_id': gradeId,
        'type': type,
        'description': description,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // COURSES
  // =============================================================================

  Future<List<ApiCourse>> getCourses() async {
    final response = await _get('/api/courses');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiCourse.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> assignCourse({
    required String grade,
    required String section,
    required String subject,
    required int teacherId,
    int weeklyPeriods = 1,
  }) async {
    final response = await _post(
      '/api/courses/assign',
      body: {
        'grade': grade,
        'section': section,
        'subject': subject,
        'teacher_id': teacherId,
        'weekly_periods': weeklyPeriods,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // ATTENDANCE
  // =============================================================================

  Future<List<ApiAttendanceEntry>> getAttendance({
    int? sectionId,
    String? date,
  }) async {
    final queryParams = <String, String>{};
    if (sectionId != null) queryParams['section_id'] = sectionId.toString();
    if (date != null) queryParams['date'] = date;
    final response = await _get('/api/attendance', queryParams: queryParams);
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiAttendanceEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveAttendance({
    required int studentUserId,
    required String grade,
    required String section,
    required String attendanceDate,
    required String subject,
    required String status,
    int? markedByUserId,
  }) async {
    final response = await _post(
      '/api/attendance/save',
      body: {
        'student_user_id': studentUserId,
        'grade': grade,
        'section': section,
        'attendance_date': attendanceDate,
        'subject': subject,
        'status': status,
        'marked_by_user_id': markedByUserId,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // TIMETABLE
  // =============================================================================

  Future<List<ApiTimetableEntry>> getTimetable() async {
    final response = await _get('/api/timetable');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiTimetableEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> getTimetableSettings() async {
    final response = await _get('/api/timetable/settings');
    await _ensureSuccess(response);
    return _decodeJson(response);
  }

  Future<void> addTimetableEntry({
    required String grade,
    required String section,
    required String day,
    required int period,
    required String subject,
    required int teacherId,
    String room = '',
  }) async {
    final response = await _post(
      '/api/timetable/entries',
      body: {
        'grade': grade,
        'section': section,
        'day': day,
        'period': period,
        'subject': subject,
        'teacher_id': teacherId,
        'room': room,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // EXAM RESULTS
  // =============================================================================

  Future<List<ApiExamResult>> getExamResults() async {
    final response = await _get('/api/exam-results');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiExamResult.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveExamResults({
    required String grade,
    required String section,
    required String subject,
    required String examType,
    required String examDate,
    required int totalHundredths,
    required Map<int, int> marksByStudent,
  }) async {
    final response = await _post(
      '/api/exam-results/save',
      body: {
        'grade': grade,
        'section': section,
        'subject': subject,
        'exam_type': examType,
        'exam_date': examDate,
        'total_hundredths': totalHundredths,
        'marks': marksByStudent,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // EXAM SCHEDULE
  // =============================================================================

  Future<List<ApiExamSchedule>> getExamSchedule() async {
    final response = await _get('/api/exam-schedule');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiExamSchedule.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createExamSchedule({
    required String grade,
    required String subject,
    required String examType,
    required String examDate,
    int? startMinute,
    int? endMinute,
    String room = '',
  }) async {
    final response = await _post(
      '/api/exam-schedule',
      body: {
        'grade': grade,
        'subject': subject,
        'exam_type': examType,
        'exam_date': examDate,
        'start_minute': startMinute,
        'end_minute': endMinute,
        'room': room,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // FEES
  // =============================================================================

  Future<List<ApiFeeCharge>> getFees() async {
    final response = await _get('/api/fees');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiFeeCharge.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> createFeeCharge({
    required int studentUserId,
    required String title,
    required int amountMinor,
    required String dueDate,
    String description = '',
  }) async {
    final response = await _post(
      '/api/fees/charge',
      body: {
        'student_user_id': studentUserId,
        'title': title,
        'amount_minor': amountMinor,
        'due_date': dueDate,
        'description': description,
      },
    );
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    return data['charge_id'] as int;
  }

  Future<void> addFeePayment({
    required int chargeId,
    required int amountMinor,
    required String paymentDate,
    String method = 'Cash',
    String reference = '',
  }) async {
    final response = await _post(
      '/api/fees/payment',
      body: {
        'charge_id': chargeId,
        'amount_minor': amountMinor,
        'payment_date': paymentDate,
        'method': method,
        'reference': reference,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // NOTIFICATIONS
  // =============================================================================

  Future<List<ApiNotification>> getNotifications() async {
    final response = await _get('/api/notifications');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiNotification.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> markNotificationRead(int notifId) async {
    final response = await _post('/api/notifications/read/$notifId');
    await _ensureSuccess(response);
  }

  // =============================================================================
  // ADMISSIONS
  // =============================================================================

  Future<List<ApiAdmission>> getAdmissions({String? status}) async {
    final response = await _get(
      '/api/admissions',
      queryParams: status != null ? {'status': status} : null,
    );
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiAdmission.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> createAdmission({
    required String applicantName,
    required String guardianName,
    required String appliedGrade,
    required String appliedSection,
    String guardianPhone = '',
    String dateOfBirth = '',
    String gender = '',
    String address = '',
  }) async {
    final response = await _post(
      '/api/admissions',
      body: {
        'applicant_name': applicantName,
        'guardian_name': guardianName,
        'applied_grade': appliedGrade,
        'applied_section': appliedSection,
        'guardian_phone': guardianPhone,
        'date_of_birth': dateOfBirth,
        'gender': gender,
        'address': address,
      },
    );
    await _ensureSuccess(response);
    final data = _decodeJson(response);
    return data['application_id'] as int;
  }

  Future<void> reviewAdmission({
    required int applicationId,
    required String status,
    String note = '',
  }) async {
    final response = await _post(
      '/api/admissions/$applicationId/review',
      body: {'status': status, 'note': note},
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // PAYROLL
  // =============================================================================

  Future<List<ApiPayrollItem>> getPayroll() async {
    final response = await _get('/api/payroll');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiPayrollItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createPayrollItem({
    required int teacherId,
    required String month,
    required int amountMinor,
  }) async {
    final response = await _post(
      '/api/payroll/run',
      body: {
        'teacher_id': teacherId,
        'month': month,
        'amount_minor': amountMinor,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // LIBRARY
  // =============================================================================

  Future<List<ApiLibraryBook>> getLibrary() async {
    final response = await _get('/api/library');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiLibraryBook.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> addLibraryBook({
    required String title,
    String author = '',
    String isbn = '',
  }) async {
    final response = await _post(
      '/api/library',
      body: {'title': title, 'author': author, 'isbn': isbn},
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // ANNOUNCEMENTS
  // =============================================================================

  Future<List<ApiAnnouncement>> getAnnouncements() async {
    final response = await _get('/api/announcements');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiAnnouncement.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createAnnouncement({
    required String title,
    required String content,
  }) async {
    final response = await _post(
      '/api/announcements',
      body: {'title': title, 'content': content},
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // DOCUMENTS
  // =============================================================================

  Future<List<ApiDocument>> getDocuments() async {
    final response = await _get('/api/documents');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiDocument.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createDocument({
    required String title,
    required String grade,
    required String section,
    required String subject,
    String description = '',
    required String fileName,
    required String fileExtension,
    required String filePath,
  }) async {
    final response = await _post(
      '/api/documents',
      body: {
        'title': title,
        'grade': grade,
        'section': section,
        'subject': subject,
        'description': description,
        'file_name': fileName,
        'file_extension': fileExtension,
        'file_path': filePath,
      },
    );
    await _ensureSuccess(response);
  }

  // =============================================================================
  // CERTIFICATES
  // =============================================================================

  Future<List<ApiCertificate>> getCertificates() async {
    final response = await _get('/api/certificates');
    await _ensureSuccess(response);
    return _decodeJsonList(response)
        .map((e) => ApiCertificate.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // =============================================================================
  // REPORT CARDS
  // =============================================================================

  Future<Map<String, dynamic>> getReportCard(int studentId) async {
    final response = await _get('/api/report-cards/$studentId');
    await _ensureSuccess(response);
    return _decodeJson(response);
  }

  // =============================================================================
  // FORGOT PASSWORD / OTP / CHANGE PASSWORD / PROFILE / ROLE SWITCH
  // =============================================================================

  Future<Map<String, dynamic>> forgotPassword({
    required String schoolCode,
    required String email,
  }) async {
    final response = await _post(
      '/api/auth/forgot-password',
      body: {'school_code': schoolCode, 'email': email},
    );
    await _ensureSuccess(response);
    return _decodeJson(response);
  }

  Future<void> verifyOtp(String code) async {
    final response = await _post('/api/auth/verify-otp', body: {'otp': code});
    await _ensureSuccess(response);
  }

  Future<void> resetPassword({
    required String password,
    required String confirmPassword,
  }) async {
    final response = await _post(
      '/api/auth/reset-password',
      body: {'password': password, 'confirm_password': confirmPassword},
    );
    await _ensureSuccess(response);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final response = await _post(
      '/api/auth/change-password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
        'confirm_password': confirmPassword,
      },
    );
    await _ensureSuccess(response);
  }

  Future<Map<String, dynamic>> profile() async {
    final response = await _get('/api/auth/profile');
    await _ensureSuccess(response);
    return _decodeJson(response);
  }

  Future<Map<String, dynamic>> switchRole(String role) async {
    final response = await _post('/api/auth/switch-role', body: {'role': role});
    await _ensureSuccess(response);
    return _decodeJson(response);
  }
}

class ApiDocument {
  const ApiDocument({
    required this.id,
    required this.title,
    required this.grade,
    required this.section,
    required this.subject,
    required this.description,
    required this.fileName,
    required this.fileExtension,
    required this.filePath,
    required this.uploadedByName,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String grade;
  final String section;
  final String subject;
  final String description;
  final String fileName;
  final String fileExtension;
  final String filePath;
  final String uploadedByName;
  final String createdAt;

  factory ApiDocument.fromJson(Map<String, dynamic> json) {
    return ApiDocument(
      id: json['id'] as int,
      title: json['title'] as String? ?? '',
      grade: json['grade'] as String? ?? '',
      section: json['section'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      description: json['description'] as String? ?? '',
      fileName: json['file_name'] as String? ?? '',
      fileExtension: json['file_extension'] as String? ?? '',
      filePath: json['file_path'] as String? ?? '',
      uploadedByName: json['uploaded_by_name'] as String? ?? '',
      createdAt: json['created_at'] as String? ?? '',
    );
  }
}

class ApiCertificate {
  const ApiCertificate({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.certificateType,
    required this.issuedAt,
  });

  final int id;
  final int studentId;
  final String studentName;
  final String certificateType;
  final String issuedAt;

  factory ApiCertificate.fromJson(Map<String, dynamic> json) {
    return ApiCertificate(
      id: json['id'] as int,
      studentId: json['student_id'] as int,
      studentName: json['student_name'] as String? ?? '',
      certificateType: json['certificate_type'] as String? ?? '',
      issuedAt: json['issued_at'] as String? ?? '',
    );
  }
}

class ApiReportCard {
  const ApiReportCard({required this.student, required this.results});

  final Map<String, dynamic> student;
  final List<dynamic> results;

  factory ApiReportCard.fromJson(Map<String, dynamic> json) {
    return ApiReportCard(
      student: json['student'] as Map<String, dynamic>? ?? {},
      results: json['results'] as List<dynamic>? ?? [],
    );
  }
}

class ApiPayrollItem {
  const ApiPayrollItem({
    required this.id,
    required this.teacherUserId,
    required this.month,
    required this.amountMinor,
    required this.status,
    required this.teacherName,
  });

  final int id;
  final int teacherUserId;
  final String month;
  final int amountMinor;
  final String status;
  final String teacherName;

  factory ApiPayrollItem.fromJson(Map<String, dynamic> json) {
    return ApiPayrollItem(
      id: json['id'] as int,
      teacherUserId: json['teacher_user_id'] as int,
      month: json['month'] as String? ?? '',
      amountMinor: (json['amount_minor'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? '',
      teacherName: json['teacher_name'] as String? ?? '',
    );
  }
}

class ApiLibraryBook {
  const ApiLibraryBook({
    required this.id,
    required this.title,
    required this.author,
    required this.isbn,
    required this.available,
  });

  final int id;
  final String title;
  final String author;
  final String isbn;
  final bool available;

  factory ApiLibraryBook.fromJson(Map<String, dynamic> json) {
    return ApiLibraryBook(
      id: json['id'] as int,
      title: json['title'] as String? ?? '',
      author: json['author'] as String? ?? '',
      isbn: json['isbn'] as String? ?? '',
      available: json['available'] as bool? ?? true,
    );
  }
}

class ApiAnnouncement {
  const ApiAnnouncement({
    required this.id,
    required this.title,
    required this.content,
    required this.createdByName,
    required this.createdAt,
    required this.isActive,
  });

  final int id;
  final String title;
  final String content;
  final String createdByName;
  final String createdAt;
  final bool isActive;

  factory ApiAnnouncement.fromJson(Map<String, dynamic> json) {
    return ApiAnnouncement(
      id: json['id'] as int,
      title: json['title'] as String? ?? '',
      content: json['content'] as String? ?? '',
      createdByName: json['created_by_name'] as String? ?? '',
      createdAt: json['created_at'] as String? ?? '',
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}
