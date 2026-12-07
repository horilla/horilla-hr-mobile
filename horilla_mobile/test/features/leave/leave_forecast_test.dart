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
import 'package:intl/intl.dart';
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
  Object? leftNow,
  Object? resetOn,
  Object? refilledOn,
  Object? report,
  bool limited = true,
}) => {
  'kind': kind,
  'requested_days': days,
  'balance_now': balanceNow,
  'available': available,
  'pending': pending,
  'left': limited ? left : null,
  'left_now': leftNow,
  'short_by': shortBy,
  'reset_on': resetOn,
  'refilled_on': refilledOn,
  'limit_leave': limited,
  'report': report,
};

String iso(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

Map<String, Object?> step(
  String event,
  DateTime date,
  num allowance,
  num carried,
  num balance, {
  bool dueNow = false,
  DateTime? scheduled,
}) => {
  'date': iso(date),
  'event': event,
  'due_now': dueNow,
  'scheduled': iso(scheduled ?? date),
  'allowance': allowance,
  'carryforward': carried,
  'balance': balance,
};

Map<String, Object?> working({
  List<Map<String, Object?>>? steps,
  List<Map<String, Object?>> booked = const [],
}) => {
  'steps': steps ?? [step('now', DateTime.now(), 1, 0, 1)],
  'booked': booked,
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

    test('a leave that comes off today and is refilled names the reset', () {
      final f = LeaveForecast.fromJson(
        verdict(left: 10, leftNow: 0, refilledOn: '2027-01-01'),
      )!;
      expect(f.left, 10);
      expect(f.leftNow, 0);
      expect(f.refilledOn, DateTime(2027, 1, 1));
    });

    test('nothing is refilled when the server names no reset', () {
      final f = LeaveForecast.fromJson(verdict())!;
      expect(f.refilledOn, isNull);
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

  group('reading the working', () {
    test('the rows, in order, with the balance after each', () {
      final today = DateTime(2026, 12, 7);
      final f = LeaveForecast.fromJson(
        verdict(
          report: working(
            steps: [
              step('now', today, 1, 0, 1),
              step('reset', today, 1, 1, 2, dueNow: true),
              step('reset', DateTime(2027, 1, 1), 1, 2, 3),
              step('expiry', DateTime(2027, 2, 1), 1, 0, 1),
            ],
          ),
        ),
      )!;
      final steps = f.report!.steps;
      expect(steps.map((s) => s.event), [
        ForecastEvent.now,
        ForecastEvent.reset,
        ForecastEvent.reset,
        ForecastEvent.expiry,
      ]);
      expect(steps.map((s) => s.balance), [1, 2, 3, 1]);
      expect(steps.map((s) => s.dueNow), [false, true, false, false]);
      expect(steps[1].date, today);
    });

    test('a late reset keeps the day it was meant for, the others do not', () {
      final today = DateTime(2026, 12, 7);
      final f = LeaveForecast.fromJson(
        verdict(
          report: working(
            steps: [
              step('now', today, 1, 0, 1),
              step(
                'reset',
                today,
                1,
                1,
                2,
                dueNow: true,
                scheduled: DateTime(2026, 11, 7),
              ),
              step('reset', DateTime(2027, 1, 1), 1, 2, 3),
            ],
          ),
        ),
      )!;
      expect(f.report!.steps.map((s) => s.scheduled), [
        null,
        DateTime(2026, 11, 7),
        null,
      ]);
    });

    test('leave already booked', () {
      final f = LeaveForecast.fromJson(
        verdict(
          report: working(
            booked: [
              {
                'start_date': '2027-01-12',
                'end_date': '2027-01-13',
                'days': 2,
                'status': 'approved',
                'forecasted': true,
              },
            ],
          ),
        ),
      )!;
      final booked = f.report!.booked.single;
      expect(booked.startDate, DateTime(2027, 1, 12));
      expect(booked.endDate, DateTime(2027, 1, 13));
      expect(booked.days, 2);
      expect(booked.status, LeaveStatus.approved);
      expect(booked.forecasted, isTrue);
    });

    test('a person who is not sent it has none', () {
      expect(LeaveForecast.fromJson(verdict())!.report, isNull);
    });

    test('rows that cannot be read are left out, and no rows is no working', () {
      final f = LeaveForecast.fromJson(
        verdict(
          report: working(
            steps: [
              step('now', DateTime.now(), 1, 0, 1),
              {'date': 'soon', 'event': 'reset', 'balance': 2},
              {'date': '2027-01-01', 'event': 'party', 'balance': 2},
            ],
          ),
        ),
      )!;
      expect(f.report!.steps, hasLength(1));
      expect(
        LeaveForecast.fromJson(verdict(report: working(steps: [])))!.report,
        isNull,
      );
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
      final reset = DateTime.now().add(const Duration(days: 40));
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            kind: 'ok_forecast',
            balanceNow: 1,
            available: 10,
            left: 8,
            resetOn: iso(reset),
          ),
        ),
      );

      expect(
        find.text(
          'Today you have 1 day. These dates fall after your leave resets '
          'on ${DateFormat('d MMM yyyy').format(reset)}, so they are taken '
          'from the new balance of 10 days. Approving it brings that reset '
          'forward.',
        ),
        findsOneWidget,
      );
      expect(find.text('FORECASTED REQUEST'), findsOneWidget);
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

    testWidgets('a reset that is already due is said to be due now', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            kind: 'ok_forecast',
            balanceNow: 1,
            available: 2,
            left: 0,
            days: 2,
            resetOn: iso(DateTime.now()),
          ),
        ),
      );

      expect(
        find.text(
          'Today you have 1 day. Your leave reset is due now, so these dates '
          'are taken from the new balance of 2 days. Approving it brings '
          'that reset forward.',
        ),
        findsOneWidget,
      );
      expect(find.text('FORECASTED REQUEST'), findsOneWidget);
    });

    testWidgets('a leave that fits today is not marked as forecasted', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(verdict()),
      );

      expect(find.text('FORECASTED REQUEST'), findsNothing);
    });

    testWidgets('a leave that cannot be covered is not marked as forecasted', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(kind: 'short', left: -1, shortBy: 1, available: 1),
        ),
      );

      expect(find.text('FORECASTED REQUEST'), findsNothing);
    });

    testWidgets('a leave the balance covers says what a later reset refills', (
      tester,
    ) async {
      final reset = DateTime.now().add(const Duration(days: 20));
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            days: 8,
            balanceNow: 8,
            available: 8,
            left: 10,
            leftNow: 0,
            refilledOn: iso(reset),
          ),
        ),
      );

      expect(
        find.text(
          'Taken from your balance as it stands today, which leaves 0 for '
          'now. The balance after counts your leave reset on '
          '${DateFormat('d MMM yyyy').format(reset)}.',
        ),
        findsOneWidget,
      );
      expect(find.text('10'), findsWidgets);
      expect(find.text('FORECASTED REQUEST'), findsNothing);
    });

    testWidgets('a refill that is due now is said to be due now', (
      tester,
    ) async {
      await pickDates(
        tester,
        answer: (_) async => LeaveForecast.fromJson(
          verdict(
            days: 8,
            balanceNow: 8,
            available: 8,
            left: 10,
            leftNow: 0,
            refilledOn: iso(DateTime.now()),
          ),
        ),
      );

      expect(
        find.text(
          'Taken from your balance as it stands today, which leaves 0 for '
          'now. The balance after counts your leave reset that is due now.',
        ),
        findsOneWidget,
      );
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

  group('the working behind the verdict', () {
    final now = DateTime.now();
    final later = now.add(const Duration(days: 40));
    String day(DateTime d) => DateFormat('d MMM yyyy').format(d);

    Future<void> open(
      WidgetTester tester, {
      required Map<String, Object?> body,
    }) async {
      tester.view.physicalSize = const Size(402 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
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
            leaveForecastProvider.overrideWith(
              (ref, q) async => LeaveForecast.fromJson(body),
            ),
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
    }

    Future<void> openForecast(WidgetTester tester) async {
      await tester.tap(find.text('See the forecast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('someone who is not sent it sees no button', (tester) async {
      await open(tester, body: verdict());
      expect(find.text('See the forecast'), findsNothing);
    });

    testWidgets('the table lists the balance now and each reset on the way', (
      tester,
    ) async {
      await open(
        tester,
        body: verdict(
          kind: 'ok_forecast',
          balanceNow: 1,
          available: 3,
          left: 1,
          resetOn: iso(later),
          report: working(
            steps: [
              step('now', now, 1, 0, 1),
              step('reset', now, 1, 1, 2, dueNow: true),
              step('reset', later, 1, 2, 3),
            ],
          ),
        ),
      );
      await openForecast(tester);

      expect(find.text('Leave forecast'), findsOneWidget);
      expect(find.text('Balance now'), findsOneWidget);
      expect(find.text('Reset (due now)'), findsOneWidget);
      expect(find.text('Reset'), findsOneWidget);
      expect(find.text(day(later)), findsOneWidget);
      expect(find.text('Left after this leave'), findsOneWidget);
      expect(
        find.text(
          'Approving brings the balance forward to the cycle starting on '
          '${day(later)}.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a leave the balance now covers still lists the reset, for '
        'reference', (tester) async {
      await open(
        tester,
        body: verdict(
          days: 8,
          balanceNow: 8,
          available: 8,
          left: 10,
          leftNow: 0,
          refilledOn: iso(now),
          report: working(
            steps: [
              step('now', now, 8, 0, 8),
              step(
                'reset',
                now,
                35,
                8,
                43,
                dueNow: true,
                scheduled: DateTime(2026, 11, 7),
              ),
            ],
          ),
        ),
      );
      await openForecast(tester);

      expect(find.text('Balance now'), findsOneWidget);
      expect(find.text('Reset (due now)'), findsOneWidget);
      expect(find.text('Scheduled 7 Nov 2026'), findsOneWidget);
      expect(find.text('Not yet applied'), findsOneWidget);
      expect(
        find.text(
          'A reset marked "Not yet applied" has passed its date without '
          'running. It is applied the next time the leave reset job runs.',
        ),
        findsOneWidget,
      );
      expect(find.text('43'), findsOneWidget);
      expect(find.text('Left after this leave'), findsOneWidget);
      expect(
        find.text(
          'Counted against the current balance, which leaves 0 for now. The '
          'balance left after this leave is counted after the reset on '
          '${DateFormat('d MMM yyyy').format(now)}.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a reset due today is still flagged as not applied', (
      tester,
    ) async {
      await open(
        tester,
        body: verdict(
          kind: 'ok_forecast',
          resetOn: iso(now),
          report: working(
            steps: [
              step('now', now, 1, 0, 1),
              step('reset', now, 1, 1, 2, dueNow: true),
            ],
          ),
        ),
      );
      await openForecast(tester);

      expect(find.text('Not yet applied'), findsOneWidget);
      expect(find.textContaining('Scheduled'), findsNothing);
    });

    testWidgets('a reset still to come is not flagged', (tester) async {
      final later = now.add(const Duration(days: 30));
      await open(
        tester,
        body: verdict(
          kind: 'ok_forecast',
          resetOn: iso(later),
          report: working(
            steps: [
              step('now', now, 1, 0, 1),
              step('reset', later, 1, 1, 2),
            ],
          ),
        ),
      );
      await openForecast(tester);

      expect(find.textContaining('Not yet applied'), findsNothing);
      expect(find.textContaining('without running'), findsNothing);
    });

    testWidgets('a reset on its own day has no scheduled line', (
      tester,
    ) async {
      await open(
        tester,
        body: verdict(
          kind: 'ok_forecast',
          resetOn: iso(now),
          report: working(
            steps: [
              step('now', now, 1, 0, 1),
              step('reset', now, 1, 1, 2),
            ],
          ),
        ),
      );
      await openForecast(tester);

      expect(find.textContaining('Scheduled'), findsNothing);
    });

    testWidgets('with no reset on the way there is nothing to list', (
      tester,
    ) async {
      await open(tester, body: verdict(report: working()));
      await openForecast(tester);

      expect(
        find.text('Counted against the current balance.'),
        findsOneWidget,
      );
      expect(find.textContaining('for now'), findsNothing);
    });

    testWidgets('a leave that cannot be covered says by how much', (
      tester,
    ) async {
      await open(
        tester,
        body: verdict(
          kind: 'short',
          days: 8,
          available: 6,
          left: -2,
          shortBy: 2,
          report: working(),
        ),
      );
      await openForecast(tester);

      expect(find.text('Short by'), findsOneWidget);
      expect(find.text('Left after this leave'), findsNothing);
      expect(
        find.text(
          'Not enough balance even after the forecast, so this request '
          'cannot be saved.',
        ),
        findsOneWidget,
      );
      expect(find.text('−8'), findsOneWidget); // this request
    });

    testWidgets('waiting requests and leave already booked are listed', (
      tester,
    ) async {
      await open(
        tester,
        body: verdict(
          pending: 1,
          report: working(
            booked: [
              {
                'start_date': iso(later),
                'end_date': iso(later.add(const Duration(days: 1))),
                'days': 2,
                'status': 'requested',
                'forecasted': true,
              },
            ],
          ),
        ),
      );
      await openForecast(tester);

      expect(find.text('Already booked'), findsOneWidget);
      expect(find.text('2 days · Waiting · Forecasted'), findsOneWidget);
      expect(find.text('Waiting requests'), findsOneWidget);
      expect(find.text('−1'), findsOneWidget);
    });
  });
}
