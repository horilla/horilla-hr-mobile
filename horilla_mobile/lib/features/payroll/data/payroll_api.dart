import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/auth/session.dart';
import 'payroll_models.dart';

/// How many payslips one request brings.
const payslipPageSize = 20;

class PayrollApi {
  PayrollApi(this._dio);

  final Dio _dio;

  /// One page of payslips, newest first, optionally narrowed by [search]
  /// (the employee's name or badge ID).
  Future<PayslipPage> fetchPayslipPage({
    int page = 1,
    String search = '',
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        '/payroll/payslip/',
        queryParameters: {
          'page': page,
          'page_size': payslipPageSize,
          if (search.isNotEmpty) 'search': search,
        },
      );
      final body = response.data;
      final raw = switch (body) {
        final Map<String, dynamic> map => map['results'],
        final List list => list,
        _ => null,
      };
      if (raw is! List) return const PayslipPage(items: [], hasMore: false);

      final count = body is Map<String, dynamic> ? body['count'] : null;
      return PayslipPage(
        items: sortNewestFirst(
          raw.map(PayslipSummary.fromJson).whereType<PayslipSummary>(),
        ),
        hasMore: body is Map<String, dynamic> && body['next'] != null,
        total: count is int ? count : null,
      );
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }

  Future<PayslipDetail> fetchPayslip(int id) async {
    try {
      final response = await _dio.get<dynamic>('/payroll/payslip/$id');
      final detail = PayslipDetail.fromJson(response.data);
      if (detail == null) throw const ApiIncompatibleServer();
      return detail;
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }
}

/// Newest period first, then the later-created one: the payslip someone opens
/// the screen for is the last one they were paid. Servers that already order
/// the list make this a no-op; older ones do not.
List<PayslipSummary> sortNewestFirst(Iterable<PayslipSummary> payslips) =>
    payslips.toList()..sort((a, b) {
      final byPeriod = b.endDate.compareTo(a.endDate);
      return byPeriod != 0 ? byPeriod : b.id.compareTo(a.id);
    });

final payrollApiProvider = Provider<PayrollApi>(
  (ref) => PayrollApi(ref.watch(apiClientProvider).dio),
);

/// The payslips loaded so far for the current search, and what is left.
class PayslipList {
  const PayslipList({
    required this.items,
    required this.hasMore,
    this.page = 1,
    this.total,
    this.loadingMore = false,
    this.loadMoreFailed = false,
  });

  final List<PayslipSummary> items;
  final bool hasMore;

  /// The last page that was loaded.
  final int page;
  final int? total;
  final bool loadingMore;
  final bool loadMoreFailed;

  PayslipList copyWith({
    List<PayslipSummary>? items,
    bool? hasMore,
    int? page,
    int? total,
    bool? loadingMore,
    bool? loadMoreFailed,
  }) => PayslipList(
    items: items ?? this.items,
    hasMore: hasMore ?? this.hasMore,
    page: page ?? this.page,
    total: total ?? this.total,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
  );
}

/// What the payroll search box currently holds.
class PayslipSearch extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) => state = value;
}

final payslipSearchProvider = NotifierProvider<PayslipSearch, String>(
  PayslipSearch.new,
);

/// The first page of payslips, with the rest added as the list is scrolled.
///
/// A new search starts the list again from the first page.
class PayslipsController extends AsyncNotifier<PayslipList> {
  /// Counts the loads that began, so a page that arrives after the list was
  /// started again (a new search, a refresh) is dropped rather than added to
  /// the wrong list.
  int _generation = 0;

  @override
  Future<PayslipList> build() async {
    _generation++;
    final search = ref.watch(payslipSearchProvider);
    final page = await ref
        .watch(payrollApiProvider)
        .fetchPayslipPage(search: search);
    return PayslipList(
      items: page.items,
      hasMore: page.hasMore,
      total: page.total,
    );
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        state.isLoading ||
        !current.hasMore ||
        current.loadingMore) {
      return;
    }
    final generation = _generation;
    state = AsyncData(
      current.copyWith(loadingMore: true, loadMoreFailed: false),
    );
    try {
      final next = await ref
          .read(payrollApiProvider)
          .fetchPayslipPage(
            page: current.page + 1,
            search: ref.read(payslipSearchProvider),
          );
      if (generation != _generation || !ref.mounted) return;

      final known = {for (final p in current.items) p.id};
      state = AsyncData(
        PayslipList(
          items: sortNewestFirst([
            ...current.items,
            ...next.items.where((p) => !known.contains(p.id)),
          ]),
          hasMore: next.hasMore,
          page: current.page + 1,
          total: next.total ?? current.total,
        ),
      );
    } on ApiFailure {
      if (generation != _generation || !ref.mounted) return;
      state = AsyncData(
        current.copyWith(loadingMore: false, loadMoreFailed: true),
      );
    }
  }
}

final payslipsProvider = AsyncNotifierProvider<PayslipsController, PayslipList>(
  PayslipsController.new,
);

final payslipProvider = FutureProvider.family<PayslipDetail, int>((ref, id) {
  return ref.watch(payrollApiProvider).fetchPayslip(id);
});

/// The configured currency symbol, when the server tells us.
///
/// Not guessed. `PayrollSettings.currency_symbol` is per-install and defaults
/// to `$`, so rendering a payslip in an assumed currency would be wrong for
/// most deployments -- and a wrong currency on a payslip is worse than none.
final currencySymbolProvider = Provider<String?>((ref) {
  return ref.watch(sessionProvider)?.capabilities.currencySymbol;
});
