/// Reading a whole DRF list rather than its first page.
library;

import 'package:dio/dio.dart';

import 'api_failure.dart';

/// The rows of a DRF list endpoint, following pages until the last one.
///
/// Horilla 1 ignores `page_size` -- every list comes back 20 rows at a time --
/// so a screen that asks for 50 and keeps the first page silently loses the
/// rest on those servers. Following `next` is correct on both kinds of
/// server; where `page_size` is honoured it is usually a single request, as
/// before.
///
/// A bare-list response (some endpoints are not paginated) is one page.
/// Failures surface as [ApiFailure], like every other API call.
///
/// ponytail: bounded by [maxPages] and [maxItems]; a list too long for that
/// belongs behind search or a server-side filter, not a longer loop.
Future<List<Object?>> fetchPages(
  Dio dio,
  String path, {
  Map<String, dynamic> query = const {},
  int pageSize = 50,
  int maxPages = 10,
  int? maxItems,
}) async {
  final rows = <Object?>[];
  for (var page = 1; page <= maxPages; page++) {
    final Object? body;
    try {
      final response = await dio.get<dynamic>(
        path,
        queryParameters: {...query, 'page_size': pageSize, 'page': page},
      );
      body = response.data;
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }

    final raw = switch (body) {
      final Map<String, dynamic> map => map['results'],
      final List<dynamic> list => list,
      _ => null,
    };
    if (raw is! List) break;
    rows.addAll(raw);

    if (maxItems != null && rows.length >= maxItems) {
      return rows.take(maxItems).toList();
    }
    if (body is! Map<String, dynamic> || body['next'] == null) break;
  }
  return rows;
}

/// The employee a request belongs to, as these endpoints write it: a bare
/// id (`employee_id` on shift, work-type and reimbursement rows) or a nested
/// employee (`requested_employee_id` on asset rows). Null when unreadable.
int? ownerOf(Object? value) => switch (value) {
  final int id => id,
  final Map<dynamic, dynamic> map when map['id'] is int => map['id'] as int,
  _ => null,
};
