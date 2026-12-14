import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/features/roster/data/roster_api.dart';
import 'package:horilla_mobile/features/roster/data/roster_models.dart';
import 'package:horilla_mobile/features/roster/ui/roster_screen.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Answers every window with a working Monday-Friday and a week off at the
/// weekend, so the screen's text can be checked without a server.
class _FakeRosterApi extends RosterApi {
  _FakeRosterApi() : super(Dio());

  @override
  Future<RosterWindow> fetch(DateTime start, DateTime end) async {
    final days = <RosterDay>[];
    for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
      final weekend = d.weekday >= 6;
      days.add(
        RosterDay(
          date: DateTime(d.year, d.month, d.day),
          kind: weekend ? RosterKind.weekOff : RosterKind.working,
          shift: weekend ? null : 'Evening',
          start: weekend ? null : '14:00',
          end: weekend ? null : '22:00',
          minHours: weekend ? null : '08:00',
        ),
      );
    }
    return RosterWindow(days: days);
  }
}

/// An older server: the roster URL does not exist.
class _MissingRosterApi extends RosterApi {
  _MissingRosterApi() : super(Dio());

  @override
  Future<RosterWindow> fetch(DateTime start, DateTime end) async =>
      throw const ApiNotFound();
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [rosterApiProvider.overrideWithValue(_FakeRosterApi())],
        child: const MaterialApp(home: RosterScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the month, the legend and the selected day', (tester) async {
    await pump(tester);

    expect(find.text('My Roster'), findsOneWidget);
    expect(find.text('Working'), findsWidgets);
    expect(find.text('Week Off'), findsWidgets);
    expect(find.text('Next 14 Days'), findsOneWidget);
  });

  testWidgets('tapping a day shows its shift and timing', (tester) async {
    await pump(tester);

    final now = DateTime.now();
    var day = DateTime(now.year, now.month, 1);
    while (day.weekday >= 6) {
      day = day.add(const Duration(days: 1));
    }
    await tester.tap(find.bySemanticsLabel(RegExp('^[A-Za-z]+ ${day.day} ')).first);
    await tester.pumpAndSettle();

    expect(find.text('Evening'), findsWidgets);
    expect(find.text('14:00 – 22:00'), findsWidgets);
    expect(find.text('Minimum 08:00 Hours'), findsOneWidget);
  });

  testWidgets('a server with no roster gets a message, not an error', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [rosterApiProvider.overrideWithValue(_MissingRosterApi())],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: RosterScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Does Not Have A Roster Yet'), findsOneWidget);
    expect(find.text('Could not load'), findsNothing);
    expect(container.read(rosterSupportedProvider), isFalse);
  });
}
