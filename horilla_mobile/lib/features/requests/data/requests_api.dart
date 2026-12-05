import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/paging.dart';
import '../../../core/auth/session.dart';
import 'request_models.dart';

class RequestsApi {
  RequestsApi(this._dio);

  final Dio _dio;

  /// Four endpoints, one list.
  ///
  /// They are fetched concurrently, and a failure in any one does not take
  /// the screen down: a person with three shift requests should still see
  /// them when the asset service is unhappy. A partial list is far more
  /// useful than an error page, and the alternative -- all-or-nothing --
  /// makes the whole tab hostage to the least reliable endpoint.
  ///
  /// Only the signed-in person's own requests. These lists are scoped by the
  /// server to what the caller may *see* -- their team's for a manager,
  /// everyone's for HR, and on Horilla 1 every asset request in the company
  /// for anyone -- but this screen is "my requests"; deciding on other
  /// people's is the Approvals tab. So each row is kept only when it belongs
  /// to [selfId], and the filter is also sent to the server wherever it
  /// accepts one, so the pages walked are mostly the person's own.
  Future<RequestInbox> fetchInbox({required int selfId}) async {
    final mine = {'employee_id': selfId};
    final results = await Future.wait([
      _collect(
        '/base/shift-requests/',
        (v) => WorkRequest.fromShiftLike(v, RequestKind.shift),
        selfId: selfId,
        query: mine,
      ),
      _collect(
        '/base/worktype-requests/',
        (v) => WorkRequest.fromShiftLike(v, RequestKind.workType),
        selfId: selfId,
        query: mine,
      ),
      // No usable filter on either kind of server: Horilla 1 ignores every
      // query parameter here.
      _collect(
        '/asset/asset-requests/',
        WorkRequest.fromAssetRequest,
        selfId: selfId,
        owner: 'requested_employee_id',
      ),
      // Note the spelling: the server's route really is "reimbusement".
      _collect(
        '/payroll/reimbusement/',
        WorkRequest.fromReimbursement,
        selfId: selfId,
      ),
    ]);

    final merged = results.expand((r) => r).toList()
      // Newest first, and anything undated last rather than pinned to the top
      // by a null sorting as epoch.
      ..sort((a, b) {
        if (a.date == null && b.date == null) return 0;
        if (a.date == null) return 1;
        if (b.date == null) return -1;
        return b.date!.compareTo(a.date!);
      });

    return RequestInbox(requests: merged);
  }

  Future<List<WorkRequest>> _collect(
    String path,
    WorkRequest? Function(Object?) parse, {
    required int selfId,
    Map<String, dynamic> query = const {},
    String owner = 'employee_id',
  }) async {
    try {
      final rows = await fetchPages(_dio, path, query: query, maxPages: 5);
      return rows
          .where((r) => r is Map && ownerOf(r[owner]) == selfId)
          .map(parse)
          .whereType<WorkRequest>()
          .toList();
    } on ApiFailure {
      // Deliberately swallowed -- see fetchInbox. One unavailable request
      // type must not blank the others.
      return const [];
    }
  }

  // --- lookups for the create screens ---------------------------------

  Future<List<RequestOption>> fetchShifts() =>
      _list('/base/employee-shift/', RequestOption.fromShift);

  Future<List<RequestOption>> fetchWorkTypes() =>
      _list('/base/worktypes/', RequestOption.fromWorkType);

  Future<List<AssetCategoryOption>> fetchAssetCategories() =>
      _list('/asset/asset-categories/', AssetCategoryOption.fromJson);

  Future<List<T>> _list<T>(String path, T? Function(Object?) parse) async {
    try {
      final response = await _dio.get<dynamic>(path);
      return _items(response.data, parse);
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }

  List<T> _items<T>(Object? body, T? Function(Object?) parse) {
    final raw = switch (body) {
      final Map<String, dynamic> map => map['results'],
      final List list => list,
      _ => null,
    };
    if (raw is! List) return const [];
    return raw.map(parse).whereType<T>().toList();
  }

  // --- creating a request ------------------------------------------------

  // employeeId is always sent explicitly: the server only auto-fills it for
  // callers without add-permission on the request, so a manager or HR user
  // (who has that permission for everyone) submitting for themselves would
  // otherwise create an orphaned request with employee_id null. Verified
  // live: without it the created record had employee_id: null; with it,
  // correctly attributed.
  Future<void> submitShiftOrWorkType(
    ShiftOrWorkTypeRequest draft,
    int employeeId,
  ) async {
    try {
      await _dio.post<dynamic>(draft.path, data: draft.toJson(employeeId));
    } on DioException catch (e) {
      final failure = e.error;
      final mapped = failure is ApiFailure ? failure : const ApiUnknown();
      // Work-type create saves the request, *then* notifies the reporting
      // manager -- and answers 400 with an empty body if that fails (no
      // manager, no work information). Reporting that as a failure invites
      // a retry and a duplicate, so look for the request first. Only for
      // the empty-body case: real validation errors arrive as ApiValidation.
      if (!draft.forShift &&
          mapped is ApiUnknown &&
          await _workTypeRequestExists(draft, employeeId)) {
        return;
      }
      throw mapped;
    }
  }

  Future<bool> _workTypeRequestExists(
    ShiftOrWorkTypeRequest draft,
    int employeeId,
  ) async {
    final wanted = draft.toJson(employeeId)['requested_date'];
    try {
      final rows = await fetchPages(
        _dio,
        '/base/worktype-requests/',
        query: {'employee_id': employeeId},
        maxPages: 3,
      );
      return rows.whereType<Map<String, dynamic>>().any(
        (r) =>
            r['employee_id'] == employeeId &&
            r['work_type_id'] == draft.requestedId &&
            r['requested_date'] == wanted &&
            r['approved'] != true &&
            r['canceled'] != true,
      );
    } on ApiFailure {
      return false;
    }
  }

  Future<void> submitAssetRequest(
    AssetRequestDraft draft,
    int employeeId,
  ) async {
    try {
      await _dio.post<dynamic>(
        '/asset/asset-requests/',
        data: draft.toJson(employeeId),
      );
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }

  Future<void> submitReimbursement(
    ReimbursementDraft draft,
    int employeeId,
  ) async {
    try {
      await _dio.post<dynamic>(
        '/payroll/reimbusement/',
        data: draft.toJson(employeeId),
      );
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }
}

final requestsApiProvider = Provider<RequestsApi>(
  (ref) => RequestsApi(ref.watch(apiClientProvider).dio),
);

final requestInboxProvider = FutureProvider<RequestInbox>((ref) {
  final selfId = ref.watch(sessionProvider)?.user.id ?? 0;
  return ref.watch(requestsApiProvider).fetchInbox(selfId: selfId);
});

final shiftOptionsProvider = FutureProvider<List<RequestOption>>((ref) {
  return ref.watch(requestsApiProvider).fetchShifts();
});

final workTypeOptionsProvider = FutureProvider<List<RequestOption>>((ref) {
  return ref.watch(requestsApiProvider).fetchWorkTypes();
});

final assetCategoryOptionsProvider = FutureProvider<List<AssetCategoryOption>>((
  ref,
) {
  return ref.watch(requestsApiProvider).fetchAssetCategories();
});
