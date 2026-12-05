/// Signing in to Horilla 1 and Horilla 2 with the same app.
///
/// Runs the real sign-in path -- probe, login, per-mode gate, store -- against
/// a fake server, because the decisions that matter are made across those
/// steps: which mode the server needs, which login URL is used, and that a
/// rejected server leaves nothing stored.
///
/// The Horilla 1 bodies are the shapes tag 1.6.1 sends: login returns an
/// access token and no refresh token or capabilities, /health/ has no
/// product/api pair, 1.6.0's broken login is a 403, and 1.3 has no
/// attendance/my-attendance/.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/api_client.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/core/api/server_mode.dart';
import 'package:horilla_mobile/core/auth/session.dart';
import 'package:horilla_mobile/core/auth/token_store.dart';
import 'package:horilla_mobile/features/auth/data/auth_models.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _host = 'https://hr.example.com';

class _MemoryTokenStore implements TokenStore {
  StoredSession? session;
  @override
  Future<StoredSession?> read() async => session;
  @override
  Future<void> write(StoredSession s) async => session = s;
  @override
  Future<void> clear() async => session = null;
}

/// A Horilla server of whichever age a test needs.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({
    required this.health,
    this.loginStatus = 200,
    Map<String, dynamic>? loginBody,
    this.myAttendanceStatus = 200,
    this.hasReports = false,
    this.perms = const {},
    this.checksFail = false,
  }) : loginBody = loginBody ?? _v1Login;

  final Map<String, dynamic> health;
  final int loginStatus;
  final Map<String, dynamic> loginBody;
  final int myAttendanceStatus;

  /// The signed-in user, as v1's check endpoints see them.
  final bool hasReports;
  final Set<String> perms;

  /// Every permission check answers 500, as a broken install might.
  final bool checksFail;

  final List<String> hits = [];
  final Set<String?> checkAuth = {};
  String? myAttendanceAuth;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    hits.add(path);
    if (path == '/health/') return _json(200, health);
    if (path.endsWith('/auth/login/')) return _json(loginStatus, loginBody);
    // v1's equivalents of the capabilities manifest. 1.6.1:
    // ReportingManagerCheck answers 200/404, CheckUserLevel 200/400.
    if (path == '/api/employee/manager-check/') {
      checkAuth.add(options.headers['Authorization'] as String?);
      if (checksFail) return _json(500, {'detail': 'boom'});
      return _json(hasReports ? 200 : 404, {});
    }
    if (path == '/api/base/check-user-level') {
      checkAuth.add(options.headers['Authorization'] as String?);
      if (checksFail) return _json(500, {'detail': 'boom'});
      final perm = options.uri.queryParameters['perm'];
      return perms.contains(perm)
          ? _json(200, {})
          : _json(400, {'error': 'No permission'});
    }
    if (path == '/api/attendance/my-attendance/') {
      myAttendanceAuth = options.headers['Authorization'] as String?;
      return _json(myAttendanceStatus, {'count': 0, 'results': []});
    }
    return _json(404, {'detail': 'Not found.'});
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

// horilla_api/api_views/auth/views.py at tag 1.6.1.
const _v1Login = {
  'employee': {
    'id': 7,
    'full_name': 'Abigail Roberts',
    'employee_profile': '/media/employee/profile/abigail.png',
  },
  'access': 'v1-access',
  'face_detection': false,
  'face_detection_image': null,
  'geo_fencing': true,
  'company_id': 1,
};

const _v2Login = {
  'employee': {'id': 7, 'full_name': 'Abigail Roberts'},
  'access': 'v2-access',
  'refresh': 'v2-refresh',
  'capabilities': {
    'version': '2.4.0',
    'role': 'employee',
    'permissions': {'view_payslip': true},
    'features': {'leave': true},
  },
  'face_detection': false,
  'geo_fencing': false,
};

const _v1Health = {'status': 'ok'};
const _v2Health = {'status': 'ok', 'product': 'horilla', 'api': 1};

void main() {
  late _MemoryTokenStore tokens;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tokens = _MemoryTokenStore();
  });

  ({ProviderContainer container, ApiClient client}) build(_FakeServer server) {
    final client = ApiClient(
      tokenStore: tokens,
      onSessionLost: () {},
      dio: Dio()..httpClientAdapter = server,
    );
    final container = ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);
    return (container: container, client: client);
  }

  Future<void> signIn(ProviderContainer c) => c
      .read(sessionProvider.notifier)
      .signIn(rawHost: _host, username: 'abigail', password: 'secret');

  group('Horilla 1 (and Horilla 2 before 2.1.8)', () {
    test('signs in in compat mode, under /api/', () async {
      final server = _FakeServer(health: _v1Health);
      final (:container, :client) = build(server);

      await signIn(container);

      expect(server.hits, contains('/api/auth/login/'));
      expect(server.hits, isNot(contains('/api/v1/auth/login/')));
      expect(tokens.session?.mode, ServerMode.compat);
      expect(tokens.session?.accessToken, 'v1-access');
      expect(tokens.session?.refreshToken, '');
      expect(client.dio.options.baseUrl, '$_host/api');

      final session = container.read(sessionProvider);
      expect(session?.user.id, 7);
      // The login flags v1 already sends carry straight through.
      expect(session?.geoFencingEnabled, isTrue);
    });

    test('the version check uses the new token, before storing it', () async {
      final server = _FakeServer(health: _v1Health);
      await signIn(build(server).container);
      expect(server.myAttendanceAuth, 'Bearer v1-access');
    });

    test('Horilla 1.3 is turned away with nothing stored', () async {
      final server = _FakeServer(health: _v1Health, myAttendanceStatus: 404);
      final (:container, client: _) = build(server);

      await expectLater(
        signIn(container),
        throwsA(
          isA<ApiIncompatibleServer>().having(
            (e) => e.message,
            'message',
            contains('1.4 or newer'),
          ),
        ),
      );
      expect(tokens.session, isNull);
      expect(container.read(sessionProvider), isNull);
    });

    test('Horilla 1.6.0 is told about its sign-in bug, not a bad password', () {
      final server = _FakeServer(
        health: _v1Health,
        loginStatus: 403,
        loginBody: {'detail': 'Authentication credentials were not provided.'},
      );
      expect(
        signIn(build(server).container),
        throwsA(
          isA<ApiIncompatibleServer>().having(
            (e) => e.message,
            'message',
            contains('1.6.1'),
          ),
        ),
      );
    });

    test('a wrong password is still a wrong password', () {
      final server = _FakeServer(
        health: _v1Health,
        loginStatus: 401,
        loginBody: {'error': 'Invalid credentials'},
      );
      expect(
        signIn(build(server).container),
        throwsA(isA<ApiUnauthenticated>()),
      );
    });

    test(
      'a site that answers /health/ but has no Horilla login is rejected',
      () async {
        final server = _FakeServer(
          health: _v1Health,
          loginStatus: 404,
          loginBody: {'detail': 'Not found.'},
        );
        await expectLater(
          signIn(build(server).container),
          throwsA(isA<ApiIncompatibleServer>()),
        );
        // Rejected by the login answer, not by the probe: the probe now
        // accepts anything that looks like Horilla.
        expect(server.hits, contains('/api/auth/login/'));
      },
    );
  });

  group('capabilities on a compat server', () {
    Future<Capabilities> capsFor(_FakeServer server) async {
      final (:container, client: _) = build(server);
      await signIn(container);
      return container.read(sessionProvider)!.capabilities;
    }

    test('an ordinary employee', () async {
      final caps = await capsFor(_FakeServer(health: _v1Health));
      expect(caps.role, 'employee');
      expect(caps.isManager, isFalse);
      expect(caps.permissions.values, everyElement(isFalse));
    });

    test('someone with direct reports is a manager who sees a team', () async {
      final caps = await capsFor(
        _FakeServer(
          health: _v1Health,
          hasReports: true,
          perms: {'leave.change_leaverequest'},
        ),
      );
      expect(caps.role, 'manager');
      expect(caps.isManager, isTrue);
      expect(caps.can('view_team'), isTrue);
      expect(caps.can('approve_leave'), isTrue);
      expect(caps.can('approve_attendance'), isFalse);
    });

    test('change_employee makes an HR executive, as full mode does', () async {
      // Outranks manager: one band per user, most privileged first.
      final caps = await capsFor(
        _FakeServer(
          health: _v1Health,
          hasReports: true,
          perms: {'employee.change_employee', 'payroll.view_payslip'},
        ),
      );
      expect(caps.role, 'hrexec');
      expect(caps.can('edit_employee'), isTrue);
      expect(caps.can('view_payslip'), isTrue);
    });

    test('profile editing stays off: the admin switch is unreadable', () async {
      final caps = await capsFor(
        _FakeServer(health: _v1Health, perms: {'employee.change_employee'}),
      );
      expect(caps.can('edit_own_profile'), isFalse);
    });

    test(
      'failing checks mean "not allowed", and sign-in still works',
      () async {
        final server = _FakeServer(
          health: _v1Health,
          hasReports: true,
          checksFail: true,
        );
        final caps = await capsFor(server);
        expect(caps.role, 'employee');
        expect(tokens.session, isNotNull);
      },
    );

    test('the checks carry the new token', () async {
      final server = _FakeServer(health: _v1Health);
      await capsFor(server);
      expect(server.checkAuth, {'Bearer v1-access'});
    });
  });

  group('Horilla 2.1.8 and later', () {
    test('signs in in full mode, under /api/v1/, as before', () async {
      final server = _FakeServer(health: _v2Health, loginBody: _v2Login);
      final (:container, :client) = build(server);

      await signIn(container);

      expect(server.hits, contains('/api/v1/auth/login/'));
      expect(tokens.session?.mode, ServerMode.full);
      expect(tokens.session?.refreshToken, 'v2-refresh');
      expect(client.dio.options.baseUrl, '$_host/api/v1');
      // The compat-only version check and capability probes are not made
      // against full servers: their login carries the manifest.
      expect(server.hits, isNot(contains('/api/attendance/my-attendance/')));
      expect(server.checkAuth, isEmpty);
      expect(
        container.read(sessionProvider)?.capabilities.can('view_payslip'),
        isTrue,
      );
    });

    test('a full server whose login lacks the mobile API is refused', () {
      final server = _FakeServer(health: _v2Health, loginBody: _v1Login);
      expect(
        signIn(build(server).container),
        throwsA(isA<ApiIncompatibleServer>()),
      );
    });
  });

  test('something that is not Horilla is rejected before any login', () async {
    final server = _FakeServer(health: {'healthy': true});
    await expectLater(
      signIn(build(server).container),
      throwsA(isA<ApiIncompatibleServer>()),
    );
    expect(server.hits.where((h) => h.contains('login')), isEmpty);
  });
}
