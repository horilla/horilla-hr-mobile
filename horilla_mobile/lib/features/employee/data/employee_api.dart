import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/paging.dart';
import '../../../core/auth/session.dart';
import 'employee_models.dart';

class EmployeeApi {
  EmployeeApi(this._dio);

  final Dio _dio;

  /// The directory.
  ///
  /// What comes back depends on what the server lets this person see: an
  /// admin gets everyone, a manager their reports, and an ordinary employee
  /// whatever the `employee_view` accessibility setting allows -- possibly
  /// only themselves. The app does not try to predict which; it renders what
  /// it is given, and says so when that is just one row.
  ///
  /// Follows pages: Horilla 1 returns 20 rows whatever page_size says, so a
  /// single page would quietly cut the directory off at 20 people.
  Future<List<DirectoryEntry>> fetchDirectory({String? search}) async {
    final rows = await fetchPages(
      _dio,
      '/employee/list/employees/',
      query: {if (search != null && search.isNotEmpty) 'search': search},
      maxItems: 500,
    );
    return rows
        .map(DirectoryEntry.fromJson)
        .whereType<DirectoryEntry>()
        .toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
  }

  Future<WorkInformation> fetchWorkInformation(int workInfoId) async {
    try {
      final response = await _dio.get<dynamic>(
        '/employee/employee-work-information/$workInfoId/',
      );
      return WorkInformation.fromJson(response.data);
    } on DioException catch (e) {
      // Work info is gated to self, manager and permission holders, so a
      // colleague's is often simply not visible. That is a normal outcome
      // rather than an error: the profile shows what it has.
      final failure = e.error;
      if (failure is ApiForbidden || failure is ApiNotFound) {
        return WorkInformation.empty;
      }
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }
}

final employeeApiProvider = Provider<EmployeeApi>(
  (ref) => EmployeeApi(ref.watch(apiClientProvider).dio),
);

/// What the directory search box currently holds.
///
/// A Notifier rather than StateProvider, which Riverpod 3 removed.
class DirectorySearch extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) => state = value;
}

final directorySearchProvider = NotifierProvider<DirectorySearch, String>(
  DirectorySearch.new,
);

final directoryProvider = FutureProvider<List<DirectoryEntry>>((ref) async {
  final search = ref.watch(directorySearchProvider);
  return ref.watch(employeeApiProvider).fetchDirectory(search: search);
});
