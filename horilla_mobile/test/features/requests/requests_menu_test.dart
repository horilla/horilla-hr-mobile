/// The Requests tab's top-right menu: one door for everything, Payslips
/// included, instead of a text link next to a plus.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:horilla_mobile/core/router/app_router.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/requests/data/request_models.dart';
import 'package:horilla_mobile/features/requests/data/requests_api.dart';
import 'package:horilla_mobile/features/requests/ui/requests_screen.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';

/// Records where the menu sent the person.
Future<List<String>> pumpRequests(WidgetTester tester) async {
  tester.view.physicalSize = const Size(402 * 3, 874 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  final visited = <String>[];
  Widget stub(String path) => Builder(
    builder: (_) {
      visited.add(path);
      return Scaffold(body: Text('page $path'));
    },
  );

  final router = GoRouter(
    initialLocation: '/requests',
    routes: [
      GoRoute(path: '/requests', builder: (_, _) => const RequestsScreen()),
      GoRoute(
        path: '/requests/shift-request',
        builder: (_, _) => stub('/requests/shift-request'),
      ),
      GoRoute(
        path: '/requests/reimburse',
        builder: (_, _) => stub('/requests/reimburse'),
      ),
      GoRoute(
        path: '/requests/asset',
        builder: (_, _) => stub('/requests/asset'),
      ),
      GoRoute(
        path: '/requests/payslips',
        builder: (_, _) => stub('/requests/payslips'),
      ),
      GoRoute(
        path: '/time/leave/apply',
        builder: (_, _) => stub('/time/leave/apply'),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        requestInboxProvider.overrideWith((ref) async => RequestInbox.empty),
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
  return visited;
}

void main() {
  testWidgets('the top bar has one menu button and no stray Payslips link', (
    tester,
  ) async {
    await pumpRequests(tester);

    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.text('Payslips'), findsNothing, reason: 'it lives in the menu');
  });

  testWidgets('the menu lists the ways to raise a request, and Payslips', (
    tester,
  ) async {
    await pumpRequests(tester);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    expect(find.text('Shift / work type'), findsOneWidget);
    expect(find.text('Reimbursement'), findsOneWidget);
    expect(find.text('Asset'), findsOneWidget);
    expect(find.text('Apply for leave'), findsOneWidget);
    expect(find.text('Payslips'), findsOneWidget);
  });

  testWidgets('Apply for leave sits just above Payslips, set apart by a line', (
    tester,
  ) async {
    await pumpRequests(tester);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final line = tester.getTopLeft(find.byType(Divider)).dy;

    expect(top('Shift / work type'), lessThan(top('Reimbursement')));
    expect(top('Reimbursement'), lessThan(top('Asset')));
    expect(top('Asset'), lessThan(line), reason: 'the line comes after Asset');
    expect(line, lessThan(top('Apply for leave')));
    expect(top('Apply for leave'), lessThan(top('Payslips')));
    expect(find.byType(Divider), findsOneWidget, reason: 'one break, not many');
  });

  testWidgets('Apply for leave in the menu opens the leave form', (
    tester,
  ) async {
    final visited = await pumpRequests(tester);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply for leave'));
    await tester.pumpAndSettle();

    expect(visited, contains('/time/leave/apply'));
    expect(find.text('What do you need?'), findsNothing, reason: 'sheet closed');
  });

  testWidgets('on a short screen every option can still be reached', (
    tester,
  ) async {
    // The height of a phone-sized browser window. The sheet used to be capped
    // at about half the screen with nothing to scroll, so the lowest options
    // were cut off and could not be tapped at all.
    tester.view.physicalSize = const Size(402 * 3, 760 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          requestInboxProvider.overrideWith((ref) async => RequestInbox.empty),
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
          routerConfig: buildRouter(initialLocation: '/requests'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    for (final option in [
      'Shift / work type',
      'Reimbursement',
      'Asset',
      'Apply for leave',
      'Payslips',
    ]) {
      await tester.ensureVisible(find.text(option));
      await tester.pump();
      expect(
        find.text(option).hitTestable(),
        findsOneWidget,
        reason: '$option must be tappable',
      );
    }
  });

  testWidgets('Payslips in the menu opens the payslips page', (tester) async {
    final visited = await pumpRequests(tester);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payslips'));
    await tester.pumpAndSettle();

    expect(visited, contains('/requests/payslips'));
    expect(find.text('What do you need?'), findsNothing, reason: 'sheet closed');
  });

  testWidgets('Reimbursement in the menu opens the claim form', (tester) async {
    final visited = await pumpRequests(tester);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reimbursement'));
    await tester.pumpAndSettle();

    expect(visited, contains('/requests/reimburse'));
  });
}
