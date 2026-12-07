/// Leave and its supporting document: what the server says about the file,
/// and how the file travels with the request.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/attachment.dart';
import 'package:horilla_mobile/core/api/error_interceptor.dart';
import 'package:horilla_mobile/features/leave/data/leave_api.dart';
import 'package:horilla_mobile/features/leave/data/leave_models.dart';

/// Remembers the one request it was given and answers 201.
class _Recorder implements HttpClientAdapter {
  RequestOptions? sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent = options;
    return ResponseBody.fromString(
      jsonEncode({'id': 9}),
      201,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(LeaveApi, _Recorder) build() {
  final recorder = _Recorder();
  final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.test/api/v1'))
    ..httpClientAdapter = recorder
    ..interceptors.add(ErrorInterceptor());
  return (LeaveApi(dio), recorder);
}

LeaveApplication application({PickedAttachment? attachment}) =>
    LeaveApplication(
      leaveTypeId: 3,
      startDate: DateTime(2026, 12, 8),
      endDate: DateTime(2026, 12, 9),
      startBreakdown: LeaveBreakdown.fullDay,
      endBreakdown: LeaveBreakdown.fullDay,
      reason: 'Fever',
      attachment: attachment,
    );

void main() {
  group('a leave type says whether it needs a document', () {
    test('"yes" means a file is required', () {
      final type = LeaveType.fromJson({
        'id': 3,
        'name': 'Medical',
        'require_attachment': 'yes',
      });
      expect(type!.requiresAttachment, isTrue);
    });

    test('"no" means it is not', () {
      final type = LeaveType.fromJson({
        'id': 1,
        'name': 'Casual',
        'require_attachment': 'no',
      });
      expect(type!.requiresAttachment, isFalse);
    });

    test('a server that does not say leaves it open', () {
      // Horilla 1 sends no such field; the file stays optional and the
      // server's answer decides.
      final type = LeaveType.fromJson({'id': 1, 'name': 'Casual'});
      expect(type!.requiresAttachment, isNull);
    });

    test('anything else is treated as not said', () {
      final type = LeaveType.fromJson({
        'id': 1,
        'name': 'Casual',
        'require_attachment': true,
      });
      expect(type!.requiresAttachment, isNull);
    });
  });

  group('applying for leave', () {
    test('without a file is plain JSON, as before', () async {
      final (api, wire) = build();

      final id = await api.apply(application(), 7);

      expect(id, 9);
      final body = wire.sent!.data;
      expect(body, isA<Map<String, dynamic>>());
      expect((body as Map)['description'], 'Fever');
      expect(body.containsKey('attachment'), isFalse);
    });

    test('with a file is a form carrying the file and the fields', () async {
      final (api, wire) = build();

      await api.apply(
        application(
          attachment: PickedAttachment(
            name: 'certificate.pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ),
        7,
      );

      final form = wire.sent!.data as FormData;
      expect(form.files.single.key, 'attachment');
      expect(form.files.single.value.filename, 'certificate.pdf');
      final fields = {for (final f in form.fields) f.key: f.value};
      expect(fields['employee_id'], '7');
      expect(fields['leave_type_id'], '3');
      expect(fields['start_date'], '2026-12-08');
      expect(fields['description'], 'Fever');
    });
  });
}
