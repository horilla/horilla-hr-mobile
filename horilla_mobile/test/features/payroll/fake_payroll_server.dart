/// A stand-in payroll server that pages, searches and remembers what it was asked.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:horilla_mobile/core/api/error_interceptor.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_api.dart';

const _people = [
  ('Priya', 'Raman', 'PEP001'),
  ('Marcus', 'Johnson', 'PEP002'),
  ('Wei', 'Zhang', 'PEP003'),
];

/// [count] payslips, newest first like the real endpoint: three employees take
/// turns, one payslip each per month going back from November 2026.
List<Map<String, Object?>> samplePayslips(int count) => [
  for (var i = 0; i < count; i++)
    () {
      final (first, last, badge) = _people[i % _people.length];
      final month = DateTime(2026, 11 - (i ~/ _people.length), 1);
      final end = DateTime(month.year, month.month + 1, 0);
      return <String, Object?>{
        'id': count - i,
        'start_date': _date(month),
        'end_date': _date(end),
        'status': 'paid',
        'gross_pay': 30000.0,
        'net_pay': 26000.0 - i,
        'deduction': 4000.0,
        'employee_first_name': first,
        'employee_last_name': last,
        'badge_id': badge,
        'department_name': 'Finance',
        'pay_head_data': {'paid_days': 21, 'unpaid_days': 0},
      };
    }(),
];

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class FakePayrollServer implements HttpClientAdapter {
  FakePayrollServer({
    int count = 45,
    this.overlap = 0,
    this.failPage,
    this.holdPage,
  }) : rows = samplePayslips(count);

  final List<Map<String, Object?>> rows;

  /// Page 2 onward starts this many rows early, as a list that changed
  /// between requests would.
  final int overlap;

  /// Answers this page with a server error, once.
  int? failPage;

  /// Keeps this page waiting until [release] is called.
  final int? holdPage;
  final _gate = Completer<void>();

  void release() => _gate.complete();

  /// Every list request, as (page, search).
  final requests = <({int page, String search})>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final query = options.queryParameters;
    final page = (query['page'] as int?) ?? 1;
    final size = (query['page_size'] as int?) ?? 20;
    final search = ((query['search'] as String?) ?? '').trim().toLowerCase();
    requests.add((page: page, search: search));

    if (page == holdPage) await _gate.future;
    if (page == failPage) {
      failPage = null;
      return _json({'detail': 'boom'}, 500);
    }

    final matching = [
      for (final row in rows)
        if (search.isEmpty ||
            '${row['employee_first_name']} ${row['employee_last_name']}'
                .toLowerCase()
                .contains(search) ||
            '${row['badge_id']}'.toLowerCase().contains(search))
          row,
    ];
    final from = ((page - 1) * size - (page > 1 ? overlap : 0)).clamp(
      0,
      matching.length,
    );
    final to = (page * size).clamp(0, matching.length);
    return _json({
      'count': matching.length,
      'next': to < matching.length ? 'more' : null,
      'previous': null,
      'results': matching.sublist(from, to),
    }, 200);
  }

  ResponseBody _json(Object body, int status) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}

  PayrollApi get api {
    final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.test/api/v1'))
      ..httpClientAdapter = this
      ..interceptors.add(ErrorInterceptor());
    return PayrollApi(dio);
  }
}
