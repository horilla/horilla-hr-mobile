/// A leave judged by the balance of its dates: the model, the call, and what
/// the apply form says about each verdict.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/core/api/error_interceptor.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/leave/data/leave_api.dart';
import 'package:horilla_mobile/features/leave/data/leave_models.dart';
import 'package:horilla_mobile/features/leave/ui/leave_apply_screen.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';

import 'leave_screen_test.dart' as leave;

/// Answers every request with one status and body, and keeps the request.
class _Wire implements HttpClientAdapter {
  _Wire(this.status, this.body);

  final int status;
  final Object? body;
  RequestOptions? sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent = options;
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

(LeaveApi, _Wire) apiAnswering(int status, Object? body) {
  final wire = _Wire(status, body);
  final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.test/api/v1'))
    ..httpClientAdapter = wire
    ..interceptors.add(ErrorInterceptor());
  return (LeaveApi(dio), wire);
}

Map<String, Object?> verdict({
  String kind = 'ok_now',
  Object? days = 2,
  Object? balanceNow = 8.5,
  Object? available = 8.5,
  Object? pending = 0,
  Object? left = 6.5,
  Object? shortBy = 0,
  Object? resetOn,
  bool limited = true,
}) => {
  'kind': kind,
  'requested_days': days,
  'balance_now': balanceNow,
  'available': available,
  'pending': pending,
  'left': limited ? left : null,
  'short_by': shortBy,
  'reset_on': resetOn,
  'limit_leave': limited,
};

const query = LeaveForecastQuery(
  leaveTypeId: 3,
  startDate: '2027-01-04',
  endDate: '2027-01-06',
  startBreakdown: LeaveBreakdown.fullDay,
  endBreakdown: LeaveBreakdown.firstHalf,
);

void main() {
  group('reading the verdict', () {
    test('a leave that fits today', () {
      final f = LeaveForecast.fromJson(verdict())!;
      expect(f.kind, LeaveForecastKind.okNow);
      expect(f.requestedDays, 2);
      expect(f.left, 6.5);
      expect(f.resetOn, isNull);
      expect(f.limited, isTrue);
    });

    test('a leave taken from the balance after a reset names the reset', () {
      final f = LeaveForecast.fromJson(
        verdict(
          kind: 'ok_forecast',
          balanceNow: 1,
          available: 10,
          left: 8,
          resetOn: '2027-01-01',
        ),
      )!;
      expect(f.kind, LeaveForecastKind.okForecast);
      expect(f.balanceNow, 1);
      expect(f.available, 10);
      expect(f.resetOn, DateTime(2027, 1, 1));
    });

    test('numbers may arrive as text', () {
      final f = LeaveForecast.fromJson(verdict(days: '1.5', left: '0.5'))!;
      expect(f.requestedDays, 1.5);
      expect(f.left, 0.5);
    });

    test('a leave type without a limit has nothing left to count', () {
      final f = LeaveForecast.fromJson(verdict(limited: false))!;
      expect(f.limited, isFalse);
      expect(f.left, isNull);
    });

    test('an answer that cannot be read is no answer', () {
      expect(LeaveForecast.fromJson(null), isNull);
      expect(LeaveForecast.fromJson('ok'), isNull);
      expect(LeaveForecast.fromJson(verdict(kind: 'maybe')), isNull);
      expect(LeaveForecast.fromJson(verdict(days: null)), isNull);
    });
  });

  group('asking the server', () {
    test('the dates, breakdowns and leave type go in the query', () async {
      final (api, wire) = apiAnswering(200, verdict());

      await api.fetchForecast(query);

      expect(wire.sent!.method, 'GET');
      expect(wire.sent!.path, '/leave/forecast/');
      expect(wire.sent!.queryParameters, {
        'leave_type_id': '3',
        'start_date': '2027-01-04',
        'end_date': '2027-01-06',
        'start_date_breakdown': 'full_day',
        'end_date_breakdown': 'first_half',
      });
    });

    test('an application asks about its own dates', () {
      final application = LeaveApplication(
        leaveTypeId: 3,
        startDate: DateTime(2027, 1, 4),
        endDate: DateTime(2027, 1, 6),
        startBreakdown: LeaveBreakdown.fullDay,
        endBreakdown: LeaveBreakdown.firstHalf,
        reason: 'Trip',
      );
      expect(application.forecastQuery, query);
    });

    test('the same question is equal, a different one is not', () {
      expect(query.hashCode, query.hashCode);
      expect(
        const LeaveForecastQuery(
          leaveTypeId: 3,
          startDate: '2027-01-04',
          endDate: '2027-01-06',
          startBreakdown: LeaveBreakdown.fullDay,
          endBreakdown: LeaveBreakdown.firstHalf,
        ),
        query,
      );
      expect(
        const LeaveForecastQuery(
          leaveTypeId: 3,
          startDate: '2027-01-04',
          endDate: '2027-01-07',
          startBreakdown: LeaveBreakdown.fullDay,
          endBreakdown: LeaveBreakdown.firstHalf,
        ),
        isNot(query),
      );
    });

    test('the verdict comes back parsed', () async {
      final (api, _) = apiAnswering(
        200,
        verdict(kind: 'short', shortBy: 2, available: 1, left: -2),
      );
      final f = await api.fetchForecast(query);
      expect(f!.kind, LeaveForecastKind.short);
      expect(f.shortBy, 2);
    });

    test('a server without the endpoint is no answer, not a failure', () async {
      final (api, _) = apiAnswering(404, {'detail': 'Not found.'});
      expect(await api.fetchForecast(query), isNull);
    });

    test('a failing server is no answer, not a failure', () async {
      final (api, _) = apiAnswering(500, {'detail': 'boom'});
      expect(await api.fetchForecast(query), isNull);
    });

    test('an ended session still ends the screen', () async {
      final (api, _) = apiAnswering(401, {'detail': 'expired'});
      await expectLater(
        api.fetchForecast(query),
        throwsA(isA<ApiUnauthenticated>()),
      );
    });
  });

  group('what the apply form says', () {
    final now = DateTime.now();
    String day(int n) =>
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${n.toString().padLeft(2, '0')}';

    /// Opens the form, taps the 20th then the 21st of this month, and returns
    /// the questions the form put to the server.
    Future<List<LeaveForecastQuery>> pickDates(
      WidgetTester tester, {
      required Future<LeaveForecast?> Function(LeaveForecastQuery) answer,
    }) async {
      tester.view.physicalSize = const Size(402 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final asked = <LeaveForecastQuery>[];
      final router = GoRouter(
        initialLocation: '/time/leave/apply',
        routes: [
          GoRoute(path: '/time', builder: (_, _) => const SizedBox()),
          GoRoute(
            path: '/time/leave/apply',
            builder: (_, _) => const LeaveApplyScreen(),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            leaveOverviewProvider.overrideWith((ref) async => leave.sample()),
            leaveForecastProvider.overrideWith((ref, q) {
              asked.add(q);
              return answer(q);
            }),
          ],
          child: MaterialApp.router(
            theme: buildAppTheme(),
            localizationsDelegates: const [
              AppL10n.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppL10n.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('20'));
      await tester.pump();
      await tester.tap(find.text('21'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return asked;
    }

    testWidgets('it asks about the dates picked, for the type chosen', (
      tester,
    ) async {
      final asked = await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(verdict()),
      );

      expect(asked.last.leaveTypeId, 1); // Casual, the first type
      expect(asked.last.startDate, day(20));
      expect(asked.last.endDate, day(21));
    });

    testWidgets('a leave that fits today is counted by the server', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(days: 1.5, left: 7, available: 8.5),
        ),
      );

      expect(find.text('1.5 days'), findsOneWidget);
      expect(find.text('About 2 days'), findsNothing);
      expect(
        find.text('Taken from your balance as it stands today.'),
        findsOneWidget,
      );
      expect(find.text('7'), findsWidgets); // balance after
    });

    testWidgets('a leave past the reset is taken from the new balance, '
        'with no warning', (tester) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            kind: 'ok_forecast',
            balanceNow: 1,
            available: 10,
            left: 8,
            resetOn: '2027-01-01',
          ),
        ),
      );

      expect(
        find.text(
          'Today you have 1 day. These dates fall after your leave resets '
          'on 1 Jan 2027, so they are taken from the new balance of 10 days.',
        ),
        findsOneWidget,
      );
      expect(find.text('8'), findsWidgets);
      expect(find.textContaining('More than your'), findsNothing);
      expect(find.textContaining('Short by'), findsNothing);
    });

    testWidgets('a leave that cannot be covered says by how much', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            kind: 'short',
            balanceNow: 1,
            available: 1,
            left: -1,
            shortBy: 1,
          ),
        ),
      );

      expect(
        find.text('Short by 1 day. You have 1 day available on these dates.'),
        findsOneWidget,
      );
      expect(find.text('0'), findsWidgets); // balance after never goes below
    });

    testWidgets('requests waiting for approval are named', (tester) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            kind: 'short',
            available: 3,
            pending: 2,
            left: -1,
            shortBy: 1,
          ),
        ),
      );

      expect(
        find.text(
          'Short by 1 day. You have 1 day available on these dates. '
          'Requests waiting for approval already hold 2 days.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('dates that give no leave days cannot be submitted', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async =>
            LeaveForecast.fromJson(verdict(days: 0, left: 8.5)),
      );

      expect(find.text('0 days'), findsOneWidget);
      expect(
        find.text(
          'These dates give 0 leave days for this leave type, so the '
          'request cannot be submitted.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a leave type without a limit has no balance to run out of', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(verdict(limited: false)),
      );

      expect(find.text('This leave type has no day limit.'), findsOneWidget);
      expect(find.text('Balance after'), findsNothing);
    });

    testWidgets('while the server is asked, the form says so', (tester) async {
      final pending = Completer<LeaveForecast?>();
      await pickDates(tester, answer: (_) => pending.future);

      expect(
        find.text('Checking your balance on these dates…'),
        findsOneWidget,
      );
      expect(find.text('About 2 days'), findsOneWidget);

      pending.complete(LeaveForecast.fromJson(verdict()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Checking your balance on these dates…'), findsNothing);
      expect(find.text('2 days'), findsOneWidget);
    });

    testWidgets('with no answer the form keeps its own estimate', (
      tester,
    ) async {
      await pickDates(tester, answer: (_) async => null);

      expect(find.text('About 2 days'), findsOneWidget);
      expect(
        find.textContaining('the server confirms the final number'),
        findsOneWidget,
      );
    });
  });
}
