/// The home screen for a compat-mode server (Horilla 1, and Horilla 2 before
/// 2.1.8), which has no /mobile/home/ aggregate.
///
/// Built from the server's separate endpoints, following the rules of
/// /mobile/home/ (horilla_api/api_views/mobile/views.py) field by field, so
/// the screen means the same thing on either kind of server:
///
/// | field          | full mode                         | here (v1 1.6.1)                      |
/// |----------------|-----------------------------------|--------------------------------------|
/// | punch          | today's activities                | attendance/checking-in               |
/// | worked         | get_forecasted_at_work            | checking-in `duration` -- same call  |
/// | overtime       | today's Attendance.overtime       | today's row in my-attendance/        |
/// | geofence       | company fence, `start`            | geofencing/setup/, else login flag   |
/// | on leave today | approved, start <= today <= end  | leave/request/?overall_leave=today   |
/// | unread         | unread notification count         | notifications list/unread `count`    |
/// | announcement   | latest visible                    | base/announcement-view, first item   |
///
/// Not available here, and shown as such rather than invented: the break
/// total (no endpoint reports it) and the pending-approvals count, for which
/// the home screen already falls back to the approvals inbox.
library;

import 'package:dio/dio.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/auth/session.dart';
import 'home_api.dart';
import 'home_models.dart';

class CompatHomeApi extends HomeApi {
  CompatHomeApi(super.dio, this._session) : _api = dio;

  final Dio _api;
  final Session _session;

  @override
  Future<HomeData> fetch() async {
    final today = _isoDate(DateTime.now());

    final results = await Future.wait<Object?>([
      // The punch card is the screen's reason to exist; without this there
      // is nothing honest to draw, so its failure is the screen's failure.
      _get('/attendance/checking-in', required: true),
      _get('/attendance/my-attendance/'),
      // Readable only with geofencing.view_geofencing on v1; an employee's
      // 403 falls back to the login flag below.
      _get('/geofencing/setup/'),
      // Managers and HR only on v1 -- an employee's 403 just means no card.
      _session.capabilities.isManager
          ? _get('/leave/request/', query: {'overall_leave': 'today'})
          : Future<Object?>.value(),
      _get('/notifications/notifications/list/unread'),
      _get('/base/announcement-view', query: {'page_size': 1}),
    ]);

    final status = _map(results[0]) ?? const <String, dynamic>{};
    final todayRow = _rows(results[1]).cast<Map<String, dynamic>?>().firstWhere(
      (r) => r?['attendance_date'] == today,
      orElse: () => null,
    );
    final fence = _map(results[2]);
    final unread = _map(results[4])?['count'];

    return HomeData(
      user: _session.user,
      capabilities: _session.capabilities,
      punch: PunchState(
        isClockedIn: status['status'] == true,
        // v1 names this key two ways depending on the branch it took.
        clockInTime: to24h(status['clock_in'] ?? status['clock_in_time']),
      ),
      geofence: GeofenceState.fromJson({
        // The fence itself is the better source when readable: it reflects
        // a change made since sign-in. The login flag is the fallback.
        'enabled': fence != null
            ? fence['start'] == true
            : _session.geoFencingEnabled,
        if (fence != null) ...{
          'latitude': fence['latitude'],
          'longitude': fence['longitude'],
          'radius_in_meters': fence['radius_in_meters'],
        },
      }),
      today: TodayTotals(
        worked: _string(status['duration']) ?? '00:00:00',
        // Unknown, not zero: see TodayTotals.breakSeconds.
        breakTime: '',
        overtime: _string(todayRow?['attendance_overtime']) ?? '00:00:00',
        minimumHour: _string(todayRow?['minimum_hour']),
      ),
      onLeaveToday: _rows(results[3])
          .map((r) {
            final employee = _map(r['employee_id']);
            return ColleagueOnLeave.fromJson({
              'id': employee?['id'],
              'name': employee?['full_name'],
              'leave_type': _map(r['leave_type_id'])?['name'],
            });
          })
          .whereType<ColleagueOnLeave>()
          .toList(),
      unreadNotifications: unread is int ? unread : 0,
      announcement: AnnouncementSummary.fromJson(_rows(results[5]).firstOrNull),
    );
  }

  /// One call; null when it fails, unless [required].
  ///
  /// An ended session is rethrown whichever call surfaces it, so the screen
  /// lands on sign-in rather than drawing a half-empty home.
  Future<Object?> _get(
    String path, {
    Map<String, dynamic>? query,
    bool required = false,
  }) async {
    try {
      return (await _api.get<dynamic>(path, queryParameters: query)).data;
    } on DioException catch (e) {
      final failure = e.error is ApiFailure
          ? e.error as ApiFailure
          : const ApiUnknown();
      if (required || failure is ApiUnauthenticated) throw failure;
      return null;
    }
  }

  /// v1's "09:05 AM" in full mode's "09:05". Anything else passes through
  /// unchanged: showing a time as sent beats hiding it.
  static String? to24h(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])$',
    ).firstMatch(value.trim());
    if (match == null) return value.trim();
    var hour = int.parse(match[1]!) % 12;
    if (match[3]!.toLowerCase() == 'pm') hour += 12;
    return '${hour.toString().padLeft(2, '0')}:${match[2]}';
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Map<String, dynamic>? _map(Object? value) =>
      value is Map<String, dynamic> ? value : null;

  static String? _string(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  /// The rows of a DRF page (`results`) or of a bare list.
  static List<Map<String, dynamic>> _rows(Object? body) {
    final list = switch (body) {
      final Map<String, dynamic> m when m['results'] is List =>
        m['results'] as List,
      final List<dynamic> l => l,
      _ => const <dynamic>[],
    };
    return list.whereType<Map<String, dynamic>>().toList();
  }
}
