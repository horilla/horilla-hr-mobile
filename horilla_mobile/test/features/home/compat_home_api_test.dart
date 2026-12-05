/// The home screen on a compat-mode server (Horilla 1, and 2.0-2.1.7).
///
/// These servers have no /mobile/home/; CompatHomeApi assembles the same
/// HomeData from their separate endpoints. Bodies are the shapes tag 1.6.1
/// sends, read from its views. Requests go through the real ApiClient stack,
/// so an expired v1 token (a 403) is handled exactly as it is in the app.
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
import 'package:horilla_mobile/features/home/data/compat_home_api.dart';
import 'package:horilla_mobile/features/home/data/home_api.dart';

const _host = 'https://hr.example.com';

String _today() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

class _MemoryTokenStore implements TokenStore {
  _MemoryTokenStore(this.session);
  StoredSession? session;
  @override
  Future<StoredSession?> read() async => session;
  @override
  Future<void> write(StoredSession s) async => session = s;
  @override
  Future<void> clear() async => session = null;
}

/// Path -> (status, body). Anything unlisted is a 404, as on a real server.
class _V1Server implements HttpClientAdapter {
  _V1Server(this.routes);
  final Map<String, (int, Object)> routes;
  final List<String> hits = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    hits.add('$path${options.uri.hasQuery ? '?${options.uri.query}' : ''}');
    final (status, body) = routes[path] ?? (404, {'detail': 'Not found.'});
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

const _forbidden = {
  'detail': 'You do not have permission to perform this action.',
};

Map<String, (int, Object)> _routes({
  Map<String, dynamic>? checkingIn,
  (int, Object)? geofence,
  (int, Object)? leave,
}) => {
  '/api/attendance/checking-in': (
    200,
    checkingIn ??
        {'status': true, 'duration': '03:12:45', 'clock_in': '09:05 AM'},
  ),
  '/api/attendance/my-attendance/': (
    200,
    {
      'count': 2,
      'next': null,
      'results': [
        // Newest first (v1 orders by -id). Today's row carries the shift.
        {
          'id': 41,
          'attendance_date': _today(),
          'minimum_hour': '08:30',
          'attendance_overtime': '00:45',
        },
        {
          'id': 40,
          'attendance_date': '2020-01-01',
          'minimum_hour': '04:00',
          'attendance_overtime': '02:00',
        },
      ],
    },
  ),
  '/api/geofencing/setup/': geofence ?? (403, _forbidden),
  '/api/leave/request/':
      leave ??
      (
        200,
        {
          'count': 1,
          'results': [
            {
              'id': 9,
              'status': 'approved',
              'employee_id': {'id': 12, 'full_name': 'Rhea Thomas'},
              'leave_type_id': {'id': 1, 'name': 'Casual Leave'},
            },
          ],
        },
      ),
  '/api/notifications/notifications/list/unread': (
    200,
    {'count': 3, 'next': null, 'results': []},
  ),
  '/api/base/announcement-view': (
    200,
    {
      'count': 1,
      'results': [
        {
          'id': 5,
          'title': 'Office closed on Friday',
          'created_at': '2026-11-20T09:00:00Z',
          'content': [],
        },
      ],
    },
  ),
};

Session _session({String role = 'employee', bool geoFencing = false}) =>
    Session(
      host: _host,
      user: const SignedInUser(id: 7, fullName: 'Abigail Roberts'),
      capabilities: Capabilities(
        role: role,
        permissions: const {},
        features: const {},
      ),
      isCleartext: false,
      geoFencingEnabled: geoFencing,
      faceDetectionEnabled: false,
      mode: ServerMode.compat,
    );

({CompatHomeApi api, _V1Server server, int Function() lost}) _build(
  Map<String, (int, Object)> routes, {
  Session? session,
}) {
  final server = _V1Server(routes);
  var lost = 0;
  final client = ApiClient(
    tokenStore: _MemoryTokenStore(
      const StoredSession(
        host: _host,
        accessToken: 'v1-access',
        refreshToken: '',
        mode: ServerMode.compat,
      ),
    ),
    onSessionLost: () => lost++,
    dio: Dio()..httpClientAdapter = server,
    refreshDio: Dio()..httpClientAdapter = server,
  )..useServer(_host, ServerMode.compat);
  return (
    api: CompatHomeApi(client.dio, session ?? _session()),
    server: server,
    lost: () => lost,
  );
}

void main() {
  group('punch', () {
    test(
      'a clocked-in v1 user, with the time in full mode\'s format',
      () async {
        final home = await _build(_routes()).api.fetch();
        expect(home.punch.isClockedIn, isTrue);
        // v1 sends "09:05 AM"; the screen expects "09:05", as full mode sends.
        expect(home.punch.clockInTime, '09:05');
        // checking-in's duration is the same get_forecasted_at_work that full
        // mode reports as "worked".
        expect(home.today.workedSeconds, 3 * 3600 + 12 * 60 + 45);
      },
    );

    test('the clocked-out branch\'s other key name is read too', () async {
      final home = await _build(
        _routes(
          checkingIn: {
            'status': false,
            'duration': '08:01:00',
            'clock_in_time': '01:30 PM',
          },
        ),
      ).api.fetch();
      expect(home.punch.isClockedIn, isFalse);
      expect(home.punch.clockInTime, '13:30');
    });

    test('no punch yet today', () async {
      final home = await _build(
        _routes(
          checkingIn: {
            'status': false,
            'duration': '00:00:00',
            'clock_in_time': null,
          },
        ),
      ).api.fetch();
      expect(home.punch.clockInTime, isNull);
    });
  });

  group('today', () {
    test(
      'shift and overtime come from today\'s row, not another day\'s',
      () async {
        final today = (await _build(_routes()).api.fetch()).today;
        expect(today.shiftSeconds, 8 * 3600 + 30 * 60);
        expect(today.hasOvertime, isTrue);
        expect(today.overtime, '00:45');
      },
    );

    test('the break is unknown, not zero', () async {
      final today = (await _build(_routes()).api.fetch()).today;
      expect(today.breakSeconds, isNull);
    });
  });

  group('geofence', () {
    test(
      'an employee who cannot read the fence still punches inside it',
      () async {
        // v1 needs geofencing.view_geofencing to read the fence; the login
        // flag is what tells the app to send a location at all.
        final home = await _build(
          _routes(),
          session: _session(geoFencing: true),
        ).api.fetch();
        expect(home.geofence.enabled, isTrue);
        expect(home.geofence.latitude, isNull);
      },
    );

    test('a readable fence supplies its centre and radius', () async {
      final home = await _build(
        _routes(
          geofence: (
            200,
            {
              'id': 1,
              'latitude': 11.2588,
              'longitude': 75.7804,
              'radius_in_meters': 200,
              'start': true,
            },
          ),
        ),
      ).api.fetch();
      expect(home.geofence.enabled, isTrue);
      expect(home.geofence.latitude, 11.2588);
      expect(home.geofence.radiusInMeters, 200);
    });

    test(
      'a readable fence switched off overrides a stale login flag',
      () async {
        final home = await _build(
          _routes(
            geofence: (
              200,
              {
                'id': 1,
                'latitude': 1,
                'longitude': 1,
                'radius_in_meters': 5,
                'start': false,
              },
            ),
          ),
          session: _session(geoFencing: true),
        ).api.fetch();
        expect(home.geofence.enabled, isFalse);
      },
    );
  });

  group('around the punch card', () {
    test('a manager sees who is on leave today', () async {
      final built = _build(_routes(), session: _session(role: 'manager'));
      final home = await built.api.fetch();
      expect(home.onLeaveToday.single.name, 'Rhea Thomas');
      expect(home.onLeaveToday.single.leaveType, 'Casual Leave');
      expect(
        built.server.hits,
        contains('/api/leave/request/?overall_leave=today'),
      );
    });

    test('an employee is not sent to the managers-only list', () async {
      final built = _build(_routes());
      final home = await built.api.fetch();
      expect(home.onLeaveToday, isEmpty);
      expect(
        built.server.hits.where((h) => h.contains('leave/request')),
        isEmpty,
      );
    });

    test('unread count and latest announcement', () async {
      final home = await _build(_routes()).api.fetch();
      expect(home.unreadNotifications, 3);
      expect(home.announcement?.title, 'Office closed on Friday');
      // No aggregate count on these servers; the screen falls back to the
      // approvals inbox, as it does for full-mode servers before #3407.
      expect(home.pendingApprovals, isNull);
    });

    test('identity and role come from the session', () async {
      final home = await _build(
        _routes(),
        session: _session(role: 'manager'),
      ).api.fetch();
      expect(home.user.id, 7);
      expect(home.capabilities.isManager, isTrue);
    });
  });

  group('failures', () {
    test('a side card failing does not blank the screen', () async {
      final routes = _routes()
        ..['/api/notifications/notifications/list/unread'] = (
          500,
          {'detail': 'boom'},
        )
        ..['/api/base/announcement-view'] = (500, {'detail': 'boom'});
      final home = await _build(routes).api.fetch();
      expect(home.punch.isClockedIn, isTrue);
      expect(home.unreadNotifications, 0);
      expect(home.announcement, isNull);
    });

    test('without the punch status there is no home to draw', () {
      final routes = _routes()
        ..['/api/attendance/checking-in'] = (500, {'detail': 'boom'});
      expect(_build(routes).api.fetch(), throwsA(isA<ApiFailure>()));
    });

    test('an expired v1 token ends the session from any call', () async {
      final expired = (
        403,
        {
          'detail': 'Given token not valid for any token type',
          'code': 'token_not_valid',
        },
      );
      final routes = _routes()..['/api/base/announcement-view'] = expired;
      final built = _build(routes);
      await expectLater(built.api.fetch(), throwsA(isA<ApiUnauthenticated>()));
      expect(built.lost(), greaterThan(0));
    });
  });

  group('to24h', () {
    test('converts v1 12-hour times', () {
      expect(CompatHomeApi.to24h('09:05 AM'), '09:05');
      expect(CompatHomeApi.to24h('9:05 pm'), '21:05');
      expect(CompatHomeApi.to24h('12:15 AM'), '00:15');
      expect(CompatHomeApi.to24h('12:15 PM'), '12:15');
    });

    test('leaves anything else as sent', () {
      expect(CompatHomeApi.to24h('09:05'), '09:05');
      expect(CompatHomeApi.to24h(''), isNull);
      expect(CompatHomeApi.to24h(null), isNull);
    });
  });

  group('homeApiProvider', () {
    HomeApi pick(Session session) {
      final container = ProviderContainer(
        overrides: [sessionProvider.overrideWith(() => _Fixed(session))],
      );
      addTearDown(container.dispose);
      return container.read(homeApiProvider);
    }

    test('a compat session gets the composed home', () {
      expect(pick(_session()), isA<CompatHomeApi>());
    });

    test('a full session keeps /mobile/home/', () {
      final full = Session(
        host: _host,
        user: const SignedInUser(id: 7, fullName: 'A'),
        capabilities: Capabilities.empty,
        isCleartext: false,
        geoFencingEnabled: false,
        faceDetectionEnabled: false,
      );
      expect(pick(full), isNot(isA<CompatHomeApi>()));
    });
  });
}

class _Fixed extends SessionController {
  _Fixed(this.value);
  final Session value;
  @override
  Session? build() => value;
}
