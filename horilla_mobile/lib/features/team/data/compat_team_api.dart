/// "Who reports to me" on a compat-mode server.
///
/// Horilla 1 has no work-information list: `employee-work-information/`
/// without an id is a server error there (1.6.1's view requires `pk`). What
/// it does have is a directory the server scopes for us
/// (EmployeeListAPIView):
///
/// * without `employee.view_employee`, a manager gets exactly their direct
///   reports -- `get_subordinate_employees()`, i.e. reporting manager = me;
/// * with it, everyone, self included.
///
/// So when the list leaves the person out, it *is* their reports. When it
/// includes them, the server handed over the whole company and each record's
/// reporting manager has to be read one by one -- bounded, and only for
/// people who can see everyone.
///
/// Everything after this (names, today's attendance, the week's leave) is
/// the same on both kinds of server.
library;

import 'package:dio/dio.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/paging.dart';
import 'team_api.dart';

class CompatTeamApi extends TeamApi {
  CompatTeamApi(super.dio) : _api = dio;

  final Dio _api;

  /// Directory rows read at most; also caps the per-person lookups.
  static const maxPeople = 500;

  /// Lookups in flight at once, so a large company does not hit the server
  /// with hundreds of requests together.
  static const _batch = 8;

  @override
  Future<Map<int, String?>> directReports(int selfId) async {
    final people = (await fetchPages(
      _api,
      '/employee/list/employees/',
      maxItems: maxPeople,
    )).whereType<Map<String, dynamic>>().toList();

    if (!people.any((row) => row['id'] == selfId)) {
      // Scoped by the server to this manager's direct reports.
      return {
        for (final row in people)
          if (row['id'] case final int id) id: TeamApi.positionOf(row),
      };
    }

    // The whole company: ask each record who it reports to.
    final others = [
      for (final row in people)
        if (row['id'] != selfId && _workInfoId(row) != null) row,
    ];
    final reports = <int, String?>{};
    for (var i = 0; i < others.length; i += _batch) {
      final batch = others.skip(i).take(_batch).toList();
      final managers = await Future.wait(
        batch.map((row) => _reportingManager(_workInfoId(row)!)),
      );
      for (var j = 0; j < batch.length; j++) {
        final id = batch[j]['id'];
        if (managers[j] == selfId && id is int) {
          reports[id] = TeamApi.positionOf(batch[j]);
        }
      }
    }
    return reports;
  }

  /// v1 writes this id as a string ("11").
  static int? _workInfoId(Map<String, dynamic> row) =>
      int.tryParse('${row['employee_work_info_id'] ?? ''}');

  /// The record's reporting manager, or null when it cannot be read. A lost
  /// session still ends the screen; one unreadable record does not.
  Future<int?> _reportingManager(int workInfoId) async {
    try {
      final body = (await _api.get<dynamic>(
        '/employee/employee-work-information/$workInfoId/',
      )).data;
      return ownerOf(body is Map ? body['reporting_manager_id'] : null);
    } on DioException catch (e) {
      if (e.error is ApiUnauthenticated) throw e.error!;
      return null;
    }
  }
}
