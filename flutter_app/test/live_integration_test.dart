import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:schoolsync_flutter/api_service.dart';
import 'package:schoolsync_flutter/live_app.dart';
import 'package:schoolsync_flutter/live_repository.dart';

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
        return http.Response(
          jsonEncode({'csrf_token': 'anonymous-csrf'}),
          200,
          headers: {'set-cookie': 'session=anonymous; HttpOnly; Secure'},
        );
      }
      if (request.url.path == '/api/auth/login') {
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
