/// Lists and per-feature differences on Horilla 1 (compat mode).
///
/// The fake server pages exactly as tag 1.6.1 does: 20 rows a page whatever
/// `page_size` says, a `next` link while more remain, and 404 "Invalid page"
/// past the end. Requests go through the real ApiClient stack in compat
/// mode, so error mapping and the session's prefix are the app's own.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/api_client.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/core/api/paging.dart';
import 'package:horilla_mobile/core/api/server_mode.dart';
import 'package:horilla_mobile/core/auth/token_store.dart';
import 'package:horilla_mobile/features/approvals/data/approval_models.dart';
import 'package:horilla_mobile/features/approvals/data/approvals_api.dart';
import 'package:horilla_mobile/features/employee/data/employee_api.dart';
import 'package:horilla_mobile/features/leave/data/leave_api.dart';
import 'package:horilla_mobile/features/notifications/data/notifications_api.dart';
import 'package:horilla_mobile/features/requests/data/requests_api.dart';
import 'package:horilla_mobile/features/team/data/compat_team_api.dart';

const _host = 'https://hr.example.com';
const _me = 7;

class _MemoryTokenStore implements TokenStore {
  @override
  Future<StoredSession?> read() async => const StoredSession(
    host: _host,
    accessToken: 'v1-access',
    refreshToken: '',
    mode: ServerMode.compat,
  );
  @override
  Future<void> write(StoredSession s) async {}
  @override
  Future<void> clear() async {}
}

/// A Horilla 1 server: paginated lists, plus fixed (status, body) routes.
class _V1 implements HttpClientAdapter {
  _V1({this.lists = const {}, this.fixed = const {}});

  final Map<String, List<Map<String, dynamic>>> lists;
  final Map<String, (int, Object)> fixed;
  final List<Uri> seen = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    seen.add(uri);
    final path = uri.path;

    if (fixed[path] case (final status, final body)) {
      return _json(status, body);
    }
    final rows = lists[path];
    if (rows == null) return _json(404, {'detail': 'Not found.'});

    // v1: page_size is ignored. 20 a page.
    const size = 20;
    final page = int.tryParse(uri.queryParameters['page'] ?? '1') ?? 1;
    final start = (page - 1) * size;
    if (page > 1 && start >= rows.length) {
      return _json(404, {'detail': 'Invalid page.'});
    }
    final end = (start + size).clamp(0, rows.length);
    return _json(200, {
      'count': rows.length,
      'next': end < rows.length ? '$_host$path?page=${page + 1}' : null,
      'previous': null,
      'results': rows.sublist(start, end),
    });
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Dio _dio(_V1 server) {
  final client = ApiClient(
    tokenStore: _MemoryTokenStore(),
    onSessionLost: () {},
    dio: Dio()..httpClientAdapter = server,
    refreshDio: Dio()..httpClientAdapter = server,
  )..useServer(_host, ServerMode.compat);
  return client.dio;
}

List<Map<String, dynamic>> _people(int n) => [
  for (var i = 1; i <= n; i++)
    {'id': i, 'employee_first_name': 'Person', 'employee_last_name': '$i'},
];

void main() {
  group('fetchPages', () {
    test('follows every page a v1 server hands out', () async {
      final server = _V1(lists: {'/api/x/': _people(45)});
      final rows = await fetchPages(_dio(server), '/x/');
      expect(rows, hasLength(45));
      expect(server.seen, hasLength(3));
    });

    test('stops at maxItems, without fetching further pages', () async {
      final server = _V1(lists: {'/api/x/': _people(100)});
      final rows = await fetchPages(_dio(server), '/x/', maxItems: 30);
      expect(rows, hasLength(30));
      expect(server.seen, hasLength(2));
    });

    test('stops at maxPages', () async {
      final server = _V1(lists: {'/api/x/': _people(100)});
      final rows = await fetchPages(_dio(server), '/x/', maxPages: 2);
      expect(rows, hasLength(40));
    });

    test('a bare-list endpoint is one page', () async {
      final server = _V1(fixed: {'/api/x/': (200, _people(3))});
      expect(await fetchPages(_dio(server), '/x/'), hasLength(3));
      expect(server.seen, hasLength(1));
    });

    test('a failure surfaces as an ApiFailure', () {
      final server = _V1(
        fixed: {
          '/api/x/': (500, {'detail': 'boom'}),
        },
      );
      expect(fetchPages(_dio(server), '/x/'), throwsA(isA<ApiFailure>()));
    });
  });

  test('ownerOf reads both ways these endpoints name an owner', () {
    expect(ownerOf(7), 7);
    expect(ownerOf({'id': 7, 'full_name': 'A'}), 7);
    expect(ownerOf(null), isNull);
    expect(ownerOf('7'), isNull);
  });

  group('lists that used to stop at 20 on Horilla 1', () {
    test('the directory', () async {
      final server = _V1(lists: {'/api/employee/list/employees/': _people(45)});
      expect(await EmployeeApi(_dio(server)).fetchDirectory(), hasLength(45));
    });

    test('notifications, up to the 50 most recent', () async {
      final server = _V1(
        lists: {
          '/api/notifications/notifications/list/all': [
            for (var i = 1; i <= 70; i++)
              {
                'id': i,
                'verb': 'Notification $i',
                'unread': true,
                'timestamp': '2026-11-01T10:00:00Z',
                'data': <String, dynamic>{},
              },
          ],
        },
      );
      expect(await NotificationsApi(_dio(server)).fetchAll(), hasLength(50));
    });
  });

  group('my requests', () {
    Map<String, dynamic> asset(int id, int owner) => {
      'id': id,
      'description': 'Laptop $id',
      'asset_request_status': 'Requested',
      'asset_request_date': '2026-11-0${id % 9 + 1}',
      // v1 and v2 both nest the owner here.
      'requested_employee_id': {'id': owner, 'full_name': 'Someone'},
    };

    test('only the person\'s own, though v1 returns everyone\'s', () async {
      // 1.6.1's asset-request list is AssetRequest.objects.all(): every
      // employee's, for anyone, ignoring query parameters. Mine are spread
      // across both pages.
      final rows = [
        for (var i = 1; i <= 30; i++) asset(i, i % 3 == 0 ? _me : 100 + i),
      ];
      final server = _V1(lists: {'/api/asset/asset-requests/': rows});
      final inbox = await RequestsApi(_dio(server)).fetchInbox(selfId: _me);
      expect(inbox.requests, hasLength(10));
    });

    test('filters shift and work-type lists server-side too', () async {
      final server = _V1(
        lists: {
          '/api/base/shift-requests/': [
            {'id': 1, 'employee_id': _me, 'shift_name': 'Night'},
            {'id': 2, 'employee_id': 99, 'shift_name': 'Day'},
          ],
        },
      );
      final inbox = await RequestsApi(_dio(server)).fetchInbox(selfId: _me);
      final shiftCalls = server.seen.where(
        (u) => u.path == '/api/base/shift-requests/',
      );
      expect(shiftCalls.first.queryParameters['employee_id'], '$_me');
      // A server that ignored the filter still cannot leak a colleague's.
      expect(inbox.requests.map((r) => r.id), [1]);
    });

    test('a colleague\'s reimbursement is not mine', () async {
      final server = _V1(
        lists: {
          '/api/payroll/reimbusement/': [
            {
              'id': 1,
              'employee_id': _me,
              'title': 'Taxi',
              'status': 'requested',
            },
            {
              'id': 2,
              'employee_id': 3,
              'title': 'Hotel',
              'status': 'requested',
            },
          ],
        },
      );
      final inbox = await RequestsApi(_dio(server)).fetchInbox(selfId: _me);
      expect(inbox.requests.map((r) => r.title), ['Taxi']);
    });
  });

  group('leave', () {
    test(
      'holidays forbidden to an employee do not take the screen down',
      () async {
        // 1.6.1's leave/holiday/ needs leave.view_holiday.
        final server = _V1(
          lists: {
            '/api/leave/available-leave/': [],
            '/api/leave/user-request/': [],
          },
          fixed: {
            '/api/leave/holiday/': (
              403,
              {'detail': 'You do not have permission to perform this action.'},
            ),
          },
        );
        final overview = await LeaveApi(_dio(server)).fetchOverview();
        expect(overview.holidays, isEmpty);
      },
    );

    test('but an expired session still ends it', () {
      final server = _V1(
        lists: {
          '/api/leave/available-leave/': [],
          '/api/leave/user-request/': [],
        },
        fixed: {
          '/api/leave/holiday/': (
            403,
            {
              'detail': 'Given token not valid for any token type',
              'code': 'token_not_valid',
            },
          ),
        },
      );
      expect(
        LeaveApi(_dio(server)).fetchOverview(),
        throwsA(isA<ApiUnauthenticated>()),
      );
    });
  });

  group('team', () {
    // 1.6.1 answers employee-work-information/ without an id with a 500:
    // the view requires pk. The fake does the same.
    const workInfoList = '/api/employee/employee-work-information/';
    Map<String, List<Map<String, dynamic>>> today(
      List<Map<String, dynamic>> directory,
    ) => {
      '/api/employee/list/employees/': directory,
      '/api/attendance/attendance/': [],
      '/api/leave/request/': [],
    };
    Map<String, dynamic> person(int id, {String? workInfo}) => {
      'id': id,
      'employee_first_name': 'Person',
      'employee_last_name': '$id',
      'job_position_name': 'Dev',
      'employee_work_info_id': ?workInfo,
    };

    test('a manager\'s directory is already their reports', () async {
      final server = _V1(
        lists: today([person(63), person(64)]),
        fixed: {workInfoList: (500, '<h1>Server Error (500)</h1>')},
      );
      final team = await CompatTeamApi(_dio(server)).fetchToday(selfId: _me);
      expect(team.members.map((m) => m.id), unorderedEquals([63, 64]));
      expect(
        server.seen.where((u) => u.path.contains('work-information')),
        isEmpty,
      );
    });

    test('someone who sees everyone gets only their own reports', () async {
      // The list includes the person themselves: the whole company.
      final server = _V1(
        lists: today([
          person(_me, workInfo: '1'),
          person(20, workInfo: '20'),
          person(21, workInfo: '21'),
          person(22, workInfo: '22'),
          person(23), // no work information
        ]),
        fixed: {
          workInfoList: (500, '<h1>Server Error (500)</h1>'),
          '${workInfoList}20/': (200, {'reporting_manager_id': _me}),
          '${workInfoList}21/': (200, {'reporting_manager_id': 99}),
          // One unreadable record drops that person, not the screen.
          '${workInfoList}22/': (404, {'detail': 'Not found.'}),
        },
      );
      final team = await CompatTeamApi(_dio(server)).fetchToday(selfId: _me);
      expect(team.members.map((m) => m.id), [20]);
    });

    test('an expired session during the lookups still ends it', () {
      final server = _V1(
        lists: today([person(_me, workInfo: '1'), person(20, workInfo: '20')]),
        fixed: {
          '${workInfoList}20/': (
            403,
            {
              'detail': 'Given token not valid for any token type',
              'code': 'token_not_valid',
            },
          ),
        },
      );
      expect(
        CompatTeamApi(_dio(server)).fetchToday(selfId: _me),
        throwsA(isA<ApiUnauthenticated>()),
      );
    });
  });

  group('approvals', () {
    final pendingLeave = {
      'id': 3,
      'status': 'requested',
      'employee_id': {'id': 12, 'full_name': 'Rhea Thomas'},
      'leave_type_id': {'name': 'Casual Leave'},
      'start_date': '2026-12-01',
      'end_date': '2026-12-02',
      'requested_days': 2,
    };

    _V1 server() => _V1(
      lists: {
        '/api/leave/request/': [pendingLeave],
      },
    );

    test('on Horilla 1, leave can be approved but not rejected', () async {
      final s = server();
      final api = ApprovalsApi(_dio(s), mode: ServerMode.compat);
      final leave = (await api.fetchInbox(selfId: _me)).items.single;
      expect(leave.kind, ApprovalKind.leave);
      expect(leave.canReject, isFalse);
      expect(leave.warning, contains('on the web'));
    });

    test('on Horilla 1, cancellations are not asked for', () async {
      // v1 answers an unknown status value with 400, not an empty list.
      final s = server();
      await ApprovalsApi(
        _dio(s),
        mode: ServerMode.compat,
      ).fetchInbox(selfId: _me);
      expect(
        s.seen.map((u) => u.queryParameters['status']),
        isNot(contains('cancel_requested')),
      );
    });

    test('full mode is unchanged', () async {
      final s = server();
      final api = ApprovalsApi(_dio(s));
      final leave = (await api.fetchInbox(selfId: _me)).items.single;
      expect(leave.canReject, isTrue);
      expect(leave.warning, isNull);
      expect(
        s.seen.map((u) => u.queryParameters['status']),
        contains('cancel_requested'),
      );
    });
  });
}
