/// The correction form against a day the server stores as `09:00:00`.
///
/// The server's form takes `HH:MM` and refuses seconds ("Enter a valid time"),
/// so what the screen shows and sends has to be `HH:MM` even though the day it
/// is correcting comes back with seconds.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:horilla_mobile/core/auth/session.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/auth/data/auth_models.dart';
import 'package:horilla_mobile/features/attendance/data/attendance_api.dart';
import 'package:horilla_mobile/features/attendance/data/attendance_models.dart';
import 'package:horilla_mobile/features/attendance/data/correction_models.dart';
import 'package:horilla_mobile/features/attendance/ui/correction_screen.dart';
import 'package:horilla_mobile/shared/widgets/app_button.dart';

const _signedIn = Session(
  host: 'http://localhost:8011',
  user: SignedInUser(id: 7, fullName: 'First Person'),
  capabilities: Capabilities.empty,
  isCleartext: true,
  geoFencingEnabled: false,
  faceDetectionEnabled: false,
);

class _SignedIn extends SessionController {
  @override
  Session? build() => _signedIn;
}

/// Answers the day the way the server does and keeps what was asked for.
class _FakeAttendance extends AttendanceApi {
  _FakeAttendance() : super(Dio());

  final asked = <AttendanceCorrection>[];

  @override
  Future<Map<String, dynamic>> fetchDay(int attendanceId) async => {
    'shift_id': 1,
    'work_type_id': 2,
    'minimum_hour': '08:00',
    'attendance_worked_hour': '08:30',
  };

  @override
  Future<void> requestCorrection(AttendanceCorrection correction) async {
    asked.add(correction);
  }
}

final _day = AttendanceDay(
  id: 11,
  date: DateTime(2026, 12, 5),
  clockIn: '09:00:00',
  clockOut: '17:30:00',
  workedHour: '08:30',
  minimumHour: '08:00',
);

void main() {
  late _FakeAttendance api;

  Future<GoRouter> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    api = _FakeAttendance();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('the day')),
        ),
        GoRoute(
          path: '/correct',
          builder: (_, _) => CorrectionScreen(day: _day),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_SignedIn.new),
          attendanceApiProvider.overrideWithValue(api),
        ],
        child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
      ),
    );
    unawaited(router.push('/correct'));
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).at(2), 'Test');
    await tester.tap(find.widgetWithText(AppButton, 'Request correction'));
    await tester.pumpAndSettle();
  }

  testWidgets('the times are shown without seconds', (tester) async {
    await open(tester);

    String field(int at) => tester
        .widget<TextField>(find.byType(TextField).at(at))
        .controller!
        .text;

    expect(field(0), '09:00');
    expect(field(1), '17:30');
  });

  testWidgets('a day left as it is is not sent, and says why', (tester) async {
    await open(tester);
    await submit(tester);

    expect(api.asked, isEmpty);
    expect(
      find.text(
        'Nothing has changed. Change the start or finish time to ask for a '
        'correction.',
      ),
      findsOneWidget,
    );
    expect(find.text('the day'), findsNothing); // still on the form
  });

  testWidgets('seconds alone are not a change', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), '09:00:30');
    await submit(tester);

    expect(api.asked, isEmpty);
    expect(find.textContaining('Nothing has changed'), findsOneWidget);
  });

  testWidgets('a changed finish goes to the server as HH:MM', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(1), '18:00:00');
    await submit(tester);

    expect(api.asked, hasLength(1));
    final json = api.asked.single.toJson();
    expect(json['attendance_clock_in'], '09:00'); // as it was, minus seconds
    expect(json['attendance_clock_out'], '18:00');
    expect(json['attendance_worked_hour'], '09:00'); // from the new times
    expect(find.text('the day'), findsOneWidget); // the screen closed
  });

  testWidgets('a start typed with seconds is sent without them', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), '09:05:00');
    await submit(tester);

    expect(api.asked.single.toJson()['attendance_clock_in'], '09:05');
  });

  testWidgets('a time that is not a time says so and sends nothing', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), '25:99');
    await submit(tester);

    expect(api.asked, isEmpty);
    expect(find.text('Use 24-hour times, for example 09:05.'), findsOneWidget);
    expect(find.text('the day'), findsNothing); // still on the form
  });
}
