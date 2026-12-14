import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/auth/session.dart';
import 'roster_models.dart';

class RosterApi {
  RosterApi(this._dio);

  final Dio _dio;

  /// The published roster from [start] to [end], both included.
  Future<RosterWindow> fetch(DateTime start, DateTime end) async {
    final day = DateFormat('yyyy-MM-dd', 'en');
    try {
      final response = await _dio.get<dynamic>(
        '/mobile/roster/',
        queryParameters: {'start': day.format(start), 'end': day.format(end)},
      );
      final window = RosterWindow.fromJson(response.data);
      if (window == null) throw const ApiIncompatibleServer();
      return window;
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }
}

final rosterApiProvider = Provider<RosterApi>(
  (ref) => RosterApi(ref.watch(apiClientProvider).dio),
);

/// The month the calendar shows, as its first day.
class RosterMonth extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  void shift(int months) => state = DateTime(state.year, state.month + months);
}

final rosterMonthProvider = NotifierProvider<RosterMonth, DateTime>(
  RosterMonth.new,
);

/// The shown month, plus the next two weeks when it is the current one so the
/// upcoming list is never cut short at a month's end. Never more than 45 days,
/// well inside the server's 62.
final rosterProvider = FutureProvider<RosterWindow>((ref) {
  final month = ref.watch(rosterMonthProvider);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final lastOfMonth = DateTime(month.year, month.month + 1, 0);
  final upcomingEnd = today.add(const Duration(days: 13));
  final isCurrent = month.year == now.year && month.month == now.month;
  final end = isCurrent && upcomingEnd.isAfter(lastOfMonth)
      ? upcomingEnd
      : lastOfMonth;
  return ref.watch(rosterApiProvider).fetch(month, end);
});
