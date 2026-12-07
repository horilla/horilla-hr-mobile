/// What the app sends for a correction, and how it shows the server's refusal.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/core/api/error_interceptor.dart';
import 'package:horilla_mobile/features/attendance/data/attendance_api.dart';
import 'package:horilla_mobile/features/attendance/data/correction_models.dart';

class _Server implements HttpClientAdapter {
  _Server(this.status, this.body);

  final int status;
  final Object? body;
  final sent = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

AttendanceApi _api(_Server server) {
  final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.test/api/v1'))
    ..httpClientAdapter = server
    ..interceptors.add(ErrorInterceptor());
  return AttendanceApi(dio);
}

final _correction = AttendanceCorrection(
  attendanceId: 11,
  employeeId: 42,
  attendanceDate: DateTime(2026, 9, 22),
  clockIn: '09:00',
  clockOut: '17:30',
  reason: 'Left late',
  currentClockIn: '09:00:00',
  currentClockOut: '17:00:00',
);

void main() {
  test('the correction is put to the day with HH:MM times', () async {
    final server = _Server(200, {});
    await _api(server).requestCorrection(_correction);

    expect(server.sent.single.method, 'PUT');
    expect(server.sent.single.path, '/attendance/attendance-request/11');
    final body = server.sent.single.data as Map;
    expect(body['attendance_clock_in'], '09:00');
    expect(body['attendance_clock_out'], '17:30');
  });

  test(
    'the server refusing a request that changes nothing is its message',
    () async {
      final server = _Server(400, {
        'error':
            'Nothing has changed. Change the check-in or check-out time '
            'before asking for a correction.',
      });

      await expectLater(
        _api(server).requestCorrection(_correction),
        throwsA(
          isA<ApiFailure>().having(
            (failure) => failure.message,
            'message',
            startsWith('Nothing has changed'),
          ),
        ),
      );
    },
  );

  test('field errors from the form are still the form\'s own', () async {
    final server = _Server(404, {
      'attendance_clock_in': ['Enter a valid time.'],
    });

    await expectLater(
      _api(server).requestCorrection(_correction),
      throwsA(
        isA<ApiValidation>().having(
          (failure) => failure.forField('attendance_clock_in'),
          'field',
          'Enter a valid time.',
        ),
      ),
    );
  });
}
