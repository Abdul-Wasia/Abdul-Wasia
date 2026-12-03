import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:schoolsync_flutter/api_service.dart';
import 'package:schoolsync_flutter/live_app.dart';
import 'package:schoolsync_flutter/live_repository.dart';
import 'package:schoolsync_flutter/document_pdf.dart';
import 'package:schoolsync_flutter/screens/applicant_screen.dart';
import 'package:schoolsync_flutter/screens/live_workspace.dart';

class MemorySessionStore implements SessionStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async {
    this.value = value;
  }

  @override
  Future<void> delete() async {
    value = null;
  }
}

const identity = {
  'success': true,
  'is_logged_in': true,
  'user_id': 17,
  'username': 'teacher',
  'user_type': 'Teacher',
  'school_id': 3,
  'school_name': 'Test School',
  'school_code': 'TEST',
  'available_roles': ['Teacher', 'FA'],
  'is_super_admin': false,
};

void main() {
  test('disposing a session ignores a pending restore safely', () async {
    final store = MemorySessionStore()
      ..value = jsonEncode({'cookie': 'session=valid', 'csrf': 'csrf'});
    final response = Completer<http.Response>();
    final started = Completer<void>();
    final session = LiveSession(
      ApiService(
        store: store,
        client: MockClient((_) {
          started.complete();
          return response.future;
        }),
      ),
    );
    final restore = session.restore();
    await started.future;
    session.dispose();
    response.complete(http.Response('{"is_logged_in":false}', 200));
    await restore;
  });

  test(
    'missing deployed API fails before sending account credentials',
    () async {
      final calls = <String>[];
      final api = ApiService(
        store: MemorySessionStore(),
        client: MockClient((request) async {
          calls.add(request.url.path);
          return http.Response('Not found', 404);
        }),
      );
      await expectLater(
        api.login(
          schoolCode: 'TEST',
          username: 'teacher',
          password: 'private-password',
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('not deployed'),
          ),
        ),
      );
      expect(calls, ['/api/auth/session']);
    },
  );

  test('corrupt secure storage is cleared without type-cast crashes', () async {
    for (final value in [
      '[]',
      '{}',
      '{"cookie":7}',
      '{"cookie":"session=ok","csrf":false}',
      '{"cookie":"session=bad;other=value"}',
    ]) {
      final store = MemorySessionStore()..value = value;
      final api = ApiService(store: store);
      await api.restoreSession();
      expect(api.sessionCookie, isNull);
      expect(store.value, isNull);
      api.dispose();
    }
  });

  test('login redirects clear protected session state', () async {
    final store = MemorySessionStore()
      ..value = jsonEncode({'cookie': 'session=valid', 'csrf': 'csrf'});
    var expired = false;
    final api = ApiService(
      store: store,
      client: MockClient(
        (_) async => http.Response('', 302, headers: {'location': '/login'}),
      ),
    );
    api.onSessionExpired = () => expired = true;
    await api.restoreSession();
    await expectLater(
      api.getJson('/api/mobile/v1/modules'),
      throwsA(isA<ApiException>()),
    );
    expect(expired, true);
    expect(store.value, isNull);
  });

  test(
    'refresh and role switch handle a signed-out session without type errors',
    () async {
      for (final switchRole in [false, true]) {
        final session = LiveSession(
          ApiService(
            store: MemorySessionStore(),
            client: MockClient(
              (request) async => http.Response(
                request.url.path == '/api/auth/user_info'
                    ? '{"is_logged_in":false}'
                    : '{"success":true,"csrf_token":"csrf"}',
                200,
              ),
            ),
          ),
        );
        session.user = ApiUser.fromJson(identity);
        await expectLater(
          switchRole ? session.switchRole('FA') : session.refreshIdentity(),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 401),
          ),
        );
        expect(session.user, isNull);
        session.dispose();
      }
    },
  );

  test(
    'multipart uploads preserve JSON list fields alongside actual bytes',
    () async {
      final api = ApiService(
        store: MemorySessionStore(),
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/session') {
            return http.Response('{"csrf_token":"csrf"}', 200);
          }
          expect(
            request.headers['content-type'],
            startsWith('multipart/form-data'),
          );
          expect(request.body, contains('name="payload"'));
          expect(request.body, contains('"section_ids":[4,7]'));
          expect(request.body, contains('%PDF-1.7 bytes'));
          return http.Response('{"success":true}', 200);
        }),
      );
      await api.upload(
        '/api/mobile/v1/modules/course/actions/assign',
        {
          'section_ids': [4, 7],
        },
        {
          'file': (
            name: 'test.pdf',
            bytes: Uint8List.fromList(utf8.encode('%PDF-1.7 bytes')),
          ),
        },
      );
    },
  );

  test('authorized server document snapshots generate a PDF with a verification QR', () async {
    final data = {
      'student': {
        'name': 'Student',
        'grade_name': 'Grade 8',
        'medical_notes': 'Not part of an academic export',
      },
      'subject_rows': [
        {
          'subject_name': 'Mathematics',
          'obtained': 87,
          'total': 100,
          'grade': 'A',
        },
      ],
      'overall_percentage': 87,
      'verification_url': 'https://school.example/verify/certificate/ABC',
    };
    final bytes = await buildSchoolDocumentPdf(
      title: 'Report card',
      data: data,
    );
    expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));
    expect(
      (data['student'] as Map)['medical_notes'],
      'Not part of an academic export',
    );
  });

  testWidgets(
    'native applicant status verifies a private code without persisting it',
    (tester) async {
      final store = MemorySessionStore();
      final api = ApiService(
        store: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/lookup')) {
            expect(jsonDecode(request.body)['access_token'], 'private-code');
            return http.Response(
              jsonEncode({
                'data': {
                  'application': {
                    'applicant_name': 'Native Applicant',
                    'status': 'Pending Review',
                    'application_ref': 'REF',
                    'applied_grade': 'Grade 8',
                  },
                  'documents': {},
                  'upload_fields': {},
                  'required_documents': [],
                },
              }),
              200,
            );
          }
          return http.Response(
            '{"data":{"admissions_open":false},"fields":[]}',
            200,
            headers: {
              'set-cookie': 'session=applicant; Secure',
              'x-csrftoken': 'csrf',
            },
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ApplicantScreen(api: api, schoolCode: 'TEST'),
        ),
      );
      await tester.tap(find.text('Open admissions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'REF');
      await tester.enterText(find.byType(TextField).at(2), 'private-code');
      await tester.ensureVisible(find.text('Verify and view status'));
      await tester.tap(find.text('Verify and view status'));
      await tester.pumpAndSettle();
      expect(find.text('Native Applicant · Pending Review'), findsOneWidget);
      expect(store.value, isNot(contains('private-code')));
      await tester.pumpWidget(const SizedBox());
      api.dispose();
    },
  );

  testWidgets('native date fields reject normalized invalid dates', (
    tester,
  ) async {
    final key = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: key,
            child: NativeApiField(
              spec: const {
                'name': 'dob',
                'label': 'Date of birth',
                'type': 'date',
                'required': true,
              },
              data: const {},
              enabled: true,
              onSave: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), '2026-02-31');
    expect(key.currentState!.validate(), false);
    await tester.enterText(find.byType(TextFormField), '2012-01-01');
    expect(key.currentState!.validate(), true);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'late account responses cannot restore old credentials or repopulate cache',
    () async {
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      final store = MemorySessionStore();
      final api = ApiService(
        store: store,
        client: MockClient((_) {
          started.complete();
          return pending.future;
        }),
      );
      final repository = LiveRepository(api);
      final read = repository.module('notices', {});
      await started.future;
      repository.clearCache();
      await api.clearSession();
      pending.complete(
        http.Response(
          '{"data":{"private":"old account"}}',
          200,
          headers: {'set-cookie': 'session=old-identity; Secure'},
        ),
      );
      await expectLater(
        read,
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
      expect(api.sessionCookie, isNull);
      expect(store.value, isNull);
    },
  );

  test(
    'protected downloads preserve filename and reject login/error documents',
    () async {
      final api = ApiService(
        store: MemorySessionStore(),
        client: MockClient(
          (_) async => http.Response(
            '%PDF-1.7 bytes',
            200,
            headers: {
              'content-type': 'application/pdf',
              'content-disposition': 'attachment; filename=academic-record.pdf',
            },
          ),
        ),
      );
      final file = await api.download('/api/mobile/v1/files/teacher-material', {
        'material_id': '9',
      });
      expect(file.fileName, 'academic-record.pdf');
      expect(utf8.decode(file.bytes), startsWith('%PDF'));
      final denied = ApiService(
        store: MemorySessionStore(),
        client: MockClient(
          (_) async => http.Response(
            '<html>Login</html>',
            200,
            headers: {'content-type': 'text/html'},
          ),
        ),
      );
      await expectLater(
        denied.download('/api/mobile/v1/files/teacher-material', {}),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test(
    'production client rejects cleartext and credential-bearing origins',
    () {
      for (final url in [
        'http://example.com',
        'https://user:password@example.com',
        'https://example.com/api',
        'https://example.com?key=value',
      ]) {
        expect(
          () => ApiService(baseUrl: url, store: MemorySessionStore()),
          throwsArgumentError,
        );
      }
      final api = ApiService(store: MemorySessionStore());
      expect(api.baseUrl, startsWith('https://schoolsync-'));
      api.dispose();
    },
  );

  test('login bootstraps CSRF, captures rotated session, never saves password, restores and logs out', () async {
    final store = MemorySessionStore();
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      expect(request.followRedirects, false);
      if (request.url.path == '/api/auth/session') {
        expect(request.headers['Content-Type'], isNull);
        return http.Response(
          jsonEncode({'csrf_token': 'anonymous-csrf'}),
          200,
          headers: {'set-cookie': 'session=anonymous; HttpOnly; Secure'},
        );
      }
      if (request.url.path == '/api/auth/login') {
        expect(request.headers['Content-Type'], 'application/json');
        expect(request.headers['X-CSRFToken'], 'anonymous-csrf');
        expect(request.headers['Cookie'], 'session=anonymous');
        return http.Response(
          jsonEncode(identity),
          200,
          headers: {
            'set-cookie': 'session=signed-identity; Secure; HttpOnly',
            'x-csrftoken': 'rotated-csrf',
          },
        );
      }
      expect(request.headers['Cookie'], 'session=signed-identity');
      expect(request.headers['X-CSRFToken'], 'rotated-csrf');
      return http.Response(
        jsonEncode(
          request.url.path.endsWith('logout') ? {'success': true} : identity,
        ),
        200,
      );
    });
    final api = ApiService(client: client, store: store);
    final user = await api.login(
      schoolCode: 'TEST',
      username: 'teacher',
      password: 'not-persisted-password',
    );
    expect(user.availableRoles, ['Teacher', 'FA']);
    expect(requests.map((r) => r.url.path).toList(), [
      '/api/auth/session',
      '/api/auth/login',
    ]);
    expect(store.value, isNot(contains('not-persisted-password')));
    final restored = ApiService(client: client, store: store);
    await restored.restoreSession();
    expect((await restored.userInfo())['user_id'], 17);
    await restored.logout();
    expect(store.value, isNull);
    expect(restored.sessionCookie, isNull);
  });

  test(
    'session expiration deletes secure state and notifies the session owner',
    () async {
      final store = MemorySessionStore()
        ..value = jsonEncode({'cookie': 'session=old', 'csrf': 'old'});
      var expired = false;
      final api = ApiService(
        store: store,
        client: MockClient(
          (_) async => http.Response('{"error":"Session expired"}', 401),
        ),
      );
      api.onSessionExpired = () => expired = true;
      await api.restoreSession();
      await expectLater(
        api.getJson('/api/mobile/v1/modules'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
      expect(expired, true);
      expect(store.value, isNull);
      expect(api.sessionCookie, isNull);
    },
  );

  test(
    'HTML and redirects produce useful errors without following redirects',
    () async {
      final api = ApiService(
        store: MemorySessionStore(),
        client: MockClient(
          (_) async => http.Response('<html>Azure error</html>', 503),
        ),
      );
      await expectLater(
        api.getJson('/api/mobile/v1/modules'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('503'),
          ),
        ),
      );
      final redirected = ApiService(
        store: MemorySessionStore(),
        client: MockClient((request) async {
          expect(request.followRedirects, false);
          return http.Response(
            '',
            302,
            headers: {'location': 'https://untrusted.example/'},
          );
        }),
      );
      await expectLater(
        redirected.getJson('/api/mobile/v1/modules'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
    },
  );

  test('cache is read-only on transport failure and never masks authorization failures', () async {
    var status = 200;
    final api = ApiService(
      store: MemorySessionStore(),
      client: MockClient((_) async {
        if (status == 0) throw http.ClientException('offline');
        return http.Response(
          jsonEncode(
            status == 200
                ? {
                    'data': {
                      'notices': [
                        {'title': 'School notice'},
                      ],
                    },
                    'actions': [],
                  }
                : {'error': 'Denied'},
          ),
          status,
        );
      }),
    );
    final repository = LiveRepository(api);
    expect((await repository.module('notices', {}))['read_only_cache'], isNull);
    status = 0;
    expect((await repository.module('notices', {}))['read_only_cache'], true);
    await expectLater(
      repository.module('notices', {'search': 'different-query'}),
      throwsA(isA<ApiException>()),
    );
    status = 403;
    await expectLater(
      repository.module('notices', {}),
      throwsA(isA<ApiException>()),
    );
    repository.clearCache();
    status = 0;
    await expectLater(
      repository.module('notices', {}),
      throwsA(isA<ApiException>()),
    );
  });

  testWidgets(
    'default startup is native live login and never opens a demo database',
    (tester) async {
      final api = ApiService(
        store: MemorySessionStore(),
        client: MockClient(
          (_) async => throw StateError(
            'Startup must not contact API without a stored session',
          ),
        ),
      );
      await tester.pumpWidget(LiveSchoolSyncApp(api: api));
      await tester.pumpAndSettle();
      expect(find.text('Live school workspace'), findsOneWidget);
      expect(find.text('School code'), findsOneWidget);
      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('Try the demo'), findsNothing);
      expect(find.byType(TextFormField), findsNWidgets(3));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('saved sessions receive server-authorized native role modules', (
    tester,
  ) async {
    final store = MemorySessionStore()
      ..value = jsonEncode({'cookie': 'session=valid', 'csrf': 'csrf'});
    final api = ApiService(
      store: store,
      client: MockClient((request) async {
        if (request.url.path == '/api/auth/user_info') {
          return http.Response(jsonEncode(identity), 200);
        }
        return http.Response(
          jsonEncode({
            'modules': [
              {'id': 'teacher-dashboard', 'title': 'Dashboard'},
              {'id': 'my-salary', 'title': 'My salary'},
            ],
            'user': identity,
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(LiveSchoolSyncApp(api: api));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, teacher'), findsOneWidget);
    expect(find.text('My salary'), findsOneWidget);
    expect(find.text('Accounts'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
