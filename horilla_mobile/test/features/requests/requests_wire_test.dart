/// What the Requests tab sends and how it orders what comes back.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/attachment.dart';
import 'package:horilla_mobile/core/api/error_interceptor.dart';
import 'package:horilla_mobile/features/requests/data/request_models.dart';
import 'package:horilla_mobile/features/requests/data/requests_api.dart';

/// Answers each (method, path) with a canned body and remembers what it got.
class _Recorder implements HttpClientAdapter {
  _Recorder(this.routes);

  final Map<String, Object?> routes;
  final sent = <String, RequestOptions>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    sent[key] = options;
    return ResponseBody.fromString(
      jsonEncode(routes[key] ?? {}),
      routes.containsKey(key) ? 200 : 404,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(RequestsApi, _Recorder) build(Map<String, Object?> routes) {
  final recorder = _Recorder(routes);
  final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.test/api/v1'))
    ..httpClientAdapter = recorder
    ..interceptors.add(ErrorInterceptor());
  return (RequestsApi(dio), recorder);
}

Map<String, Object?> page(List<Map<String, Object?>> rows) => {
  'count': rows.length,
  'next': null,
  'results': rows,
};

void main() {
  group('the inbox lists the last request raised first', () {
    test('across all four kinds, by creation time', () async {
      final (api, _) = build({
        'GET /base/shift-requests/': page([
          {
            'id': 1,
            'employee_id': 7,
            'description': 'Night classes',
            'shift_name': 'Night',
            'requested_date': '2026-12-05',
            'created_at': '2026-12-05T09:00:00Z',
          },
        ]),
        'GET /base/worktype-requests/': page([
          {
            'id': 2,
            'employee_id': 7,
            'description': 'Moving out of town',
            'work_type_name': 'Remote',
            'requested_date': '2026-07-01',
            'created_at': '2026-12-05T11:00:00Z',
          },
        ]),
        'GET /asset/asset-requests/': page([
          {
            'id': 3,
            'requested_employee_id': 7,
            'description': 'i need a car',
            'asset_request_date': '2026-07-24',
            'created_at': '2026-07-24T08:00:00Z',
          },
        ]),
        'GET /payroll/reimbusement/': page([
          {
            'id': 4,
            'employee_id': 7,
            'title': 'Taxi',
            'allowance_on': '2026-12-01',
            'created_at': '2026-12-02T08:00:00Z',
          },
        ]),
      });

      final inbox = await api.fetchInbox(selfId: 7);

      // The work type request has the oldest date but was raised last.
      expect(inbox.requests.map((r) => r.title), [
        'Moving out of town',
        'Night classes',
        'Taxi',
        'i need a car',
      ]);
    });
  });

  group('a shift or work type request', () {
    final from = DateTime(2026, 12, 8);

    test('marked permanent goes out with the flag and no end date', () async {
      final (api, wire) = build({'POST /base/worktype-requests/': {}});
      await api.submitShiftOrWorkType(
        ShiftOrWorkTypeRequest(
          forShift: false,
          requestedId: 4,
          previousId: null,
          requestedDate: from,
          isPermanent: true,
          reason: 'Moving out of town',
        ),
        7,
      );

      final body =
          wire.sent['POST /base/worktype-requests/']!.data
              as Map<String, dynamic>;
      expect(body['is_permanent_work_type'], isTrue);
      expect(body.containsKey('requested_till'), isFalse);
    });
  });

  group('a reimbursement claim', () {
    final claim = ReimbursementDraft(
      title: 'Taxi',
      amount: 250,
      incurredOn: DateTime(2026, 12, 5),
    );

    test('without a receipt is sent as plain JSON, as before', () async {
      final (api, wire) = build({'POST /payroll/reimbusement/': {}});
      await api.submitReimbursement(claim, 7);

      final body = wire.sent['POST /payroll/reimbusement/']!.data;
      expect(body, isA<Map<String, dynamic>>());
      expect((body as Map)['title'], 'Taxi');
    });

    test('with a receipt is sent as a form carrying the file', () async {
      final (api, wire) = build({'POST /payroll/reimbusement/': {}});
      await api.submitReimbursement(
        ReimbursementDraft(
          title: claim.title,
          amount: claim.amount,
          incurredOn: claim.incurredOn,
          attachment: PickedAttachment(
            name: 'receipt.pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ),
        7,
      );

      final body = wire.sent['POST /payroll/reimbusement/']!.data;
      expect(body, isA<FormData>());
      final form = body as FormData;
      expect(form.fields.map((f) => f.key), contains('title'));
      expect(form.files.single.key, 'attachment');
      expect(form.files.single.value.filename, 'receipt.pdf');
      expect(form.files.single.value.length, 3);
    });
  });
}
