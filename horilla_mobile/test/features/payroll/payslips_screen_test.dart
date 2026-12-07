/// The Payroll screen: whose payslip each one is, search, and scrolling for more.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/core/theme/tokens.dart';
import 'package:horilla_mobile/shared/widgets/app_card.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_api.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_models.dart';
import 'package:horilla_mobile/features/payroll/ui/payslip_detail_screen.dart';
import 'package:horilla_mobile/features/payroll/ui/payslips_screen.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';

import 'fake_payroll_server.dart';

Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen,
  List<Override> overrides, {
  double height = 874,
}) async {
  tester.view.physicalSize = Size(402 * 3, height * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: '/page',
    routes: [
      GoRoute(path: '/home', builder: (_, _) => const SizedBox()),
      GoRoute(path: '/page', builder: (_, _) => screen),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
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
  await tester.pump(const Duration(milliseconds: 100));
}

Future<FakePayrollServer> pumpPayroll(
  WidgetTester tester, {
  int count = 45,
  FakePayrollServer? server,
  double height = 874,
}) async {
  final fake = server ?? FakePayrollServer(count: count);
  await pumpScreen(tester, const PayslipsScreen(), [
    payrollApiProvider.overrideWithValue(fake.api),
  ], height: height);
  return fake;
}

Future<void> typeSearch(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  // Past the typing pause, then the request and the rebuild.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('whose payslip it is', () {
    testWidgets('the latest card and every row name the employee', (
      tester,
    ) async {
      await pumpPayroll(tester);

      expect(find.text('LATEST · NOVEMBER 2026'), findsOneWidget);
      // The latest payslip is Priya Raman's, so her name is on the card, and
      // the rows below carry the others.
      expect(find.text('Priya Raman'), findsWidgets);
      expect(find.text('Marcus Johnson'), findsWidgets);
      expect(find.text('Wei Zhang'), findsWidgets);
    });

    testWidgets('a row says the month and days under the name', (tester) async {
      await pumpPayroll(tester);

      expect(
        find.text('November 2026 · Paid days 21 · LOP 0'),
        findsWidgets,
      );
    });

    testWidgets('on a server that sends no name, the row shows the month', (
      tester,
    ) async {
      final server = FakePayrollServer(count: 3);
      for (final row in server.rows) {
        row
          ..remove('employee_first_name')
          ..remove('employee_last_name');
      }
      await pumpPayroll(tester, server: server);

      expect(find.text('Priya Raman'), findsNothing);
      expect(find.text('November 2026'), findsWidgets);
    });
  });

  group('scrolling', () {
    testWidgets('only the first page is asked for until the list is scrolled', (
      tester,
    ) async {
      final server = await pumpPayroll(tester);

      expect(server.requests.map((r) => r.page), [1]);
    });

    testWidgets('reaching the end loads the next page, and the one after', (
      tester,
    ) async {
      final server = await pumpPayroll(tester);

      for (var i = 0; i < 4; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -2500));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(server.requests.map((r) => r.page), containsAllInOrder([1, 2, 3]));
      expect(server.requests.where((r) => r.page == 3), hasLength(1));
    });

    testWidgets('a screen tall enough to show a whole page loads the next', (
      tester,
    ) async {
      // On a tablet or a desktop browser twenty rows fit with nothing to
      // scroll, so the end of the list is never "reached" by scrolling.
      final server = await pumpPayroll(tester, count: 21, height: 3000);
      await tester.pump(const Duration(milliseconds: 200));

      expect(server.requests.map((r) => r.page), [1, 2]);
    });
  });

  group('search', () {
    testWidgets('has a box asking for a name or badge ID', (tester) async {
      await pumpPayroll(tester);

      expect(find.text('Search by name or badge ID'), findsOneWidget);
    });

    testWidgets('typing sends the term to the server and shows the hits', (
      tester,
    ) async {
      final server = await pumpPayroll(tester);

      await typeSearch(tester, 'Zhang');

      expect(server.requests.last, (page: 1, search: 'zhang'));
      expect(find.text('15 PAYSLIPS'), findsOneWidget);
      expect(find.text('Wei Zhang'), findsWidgets);
      expect(find.text('Priya Raman'), findsNothing);
    });

    testWidgets('results are results, not a "latest" payslip', (tester) async {
      await pumpPayroll(tester);
      expect(find.textContaining('LATEST'), findsOneWidget);

      await typeSearch(tester, 'Zhang');

      expect(find.textContaining('LATEST'), findsNothing);
    });

    testWidgets('waits for a pause in typing before asking', (tester) async {
      final server = await pumpPayroll(tester);

      await tester.enterText(find.byType(TextField), 'Z');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'Zh');
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.requests, hasLength(1), reason: 'still typing');

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.requests, hasLength(2));
      expect(server.requests.last.search, 'zh');
    });

    testWidgets('no hit says so', (tester) async {
      await pumpPayroll(tester);

      await typeSearch(tester, 'nobody');

      expect(find.text('NO MATCHES'), findsOneWidget);
    });

    testWidgets('clearing the box brings the full list back', (tester) async {
      final server = await pumpPayroll(tester);
      await typeSearch(tester, 'Zhang');

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));

      expect(server.requests.last, (page: 1, search: ''));
      expect(find.textContaining('LATEST'), findsOneWidget);
    });
  });

  group('the payslip page', () {
    PayslipDetail detail({String? name = 'Priya Raman'}) => PayslipDetail(
      summary: PayslipSummary(
        id: 7,
        startDate: DateTime(2026, 11),
        endDate: DateTime(2026, 11, 30),
        netPay: 26000,
        grossPay: 30000,
        deduction: 4000,
        employeeName: name,
        badgeId: name == null ? null : 'PEP001',
        department: name == null ? null : 'Finance',
      ),
      earnings: const [PayComponent(title: 'Basic', amount: 30000)],
      deductions: const [PayComponent(title: 'Tax', amount: 4000)],
    );

    Future<void> openDetail(
      WidgetTester tester,
      PayslipDetail value, {
      double height = 874,
    }) => pumpScreen(tester, const PayslipDetailScreen(payslipId: 7), [
      payslipProvider.overrideWith((ref, id) async => value),
    ], height: height);

    /// A monthly payslip with loss of pay already taken off its basic pay.
    PayslipDetail workings({
      bool hourly = false,
      bool lossInBasic = true,
      double? lossOfPay = 3333.33,
      double? partialPayDays,
    }) => PayslipDetail(
      summary: PayslipSummary(
        id: 7,
        startDate: DateTime(2026, 11),
        endDate: DateTime(2026, 11, 30),
        netPay: 19291.67,
        grossPay: 22641.67,
        deduction: 3350,
        paidDays: 26,
        unpaidDays: 4,
      ),
      earnings: const [PayComponent(title: 'House Rent Allowance', amount: 975)],
      deductions: const [PayComponent(title: 'Social Security', amount: 3350)],
      basicPay: 21666.67,
      contractWage: 25000,
      lossOfPay: lossOfPay,
      taxableGrossPay: 22000,
      partialPayDays: partialPayDays,
      hourly: hourly,
      lossInBasic: lossInBasic,
    );

    double top(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text)).dy;

    testWidgets('shows who it belongs to and the period', (tester) async {
      await openDetail(tester, detail());

      expect(find.text('EMPLOYEE'), findsOneWidget);
      expect(find.text('Priya Raman'), findsOneWidget);
      expect(find.text('PEP001'), findsOneWidget);
      expect(find.text('Finance'), findsOneWidget);
      expect(find.text('1 Nov – 30 Nov 2026'), findsOneWidget);
    });

    testWidgets('without an employee in the data, shows no empty card', (
      tester,
    ) async {
      await openDetail(tester, detail(name: null));

      expect(find.text('EMPLOYEE'), findsNothing);
      expect(find.text('NET PAY'), findsOneWidget);
    });

    testWidgets('shows the basic pay and loss of pay figures', (tester) async {
      await openDetail(tester, workings(), height: 2400);

      for (final text in [
        'Actual basic pay',
        '25,000',
        'Paid days',
        '26',
        'LOP days',
        'Updated basic pay',
        'Taxable gross pay',
        '22,000',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      // The updated basic pay is in the summary and again as the Basic pay row.
      expect(find.text('21,666.67'), findsNWidgets(2));
      // The LOP days are in the summary and again in the salary adjustment.
      expect(find.text('4'), findsNWidgets(2));
    });

    testWidgets('basic pay heads the earnings', (tester) async {
      await openDetail(tester, workings(), height: 2400);

      expect(find.text('Basic pay'), findsOneWidget);
      expect(
        top(tester, 'Basic pay'),
        lessThan(top(tester, 'House Rent Allowance')),
      );
    });

    group('loss of pay already off the basic pay', () {
      final card = find.byKey(const Key('salaryAdjustments'));

      Finder inCard(String text) =>
          find.descendant(of: card, matching: find.text(text));

      testWidgets('is a salary adjustment, with its days and amount', (
        tester,
      ) async {
        await openDetail(tester, workings(), height: 2400);

        for (final text in [
          'SALARY ADJUSTMENTS',
          'Description',
          'Days',
          'Amount',
          'Loss of pay (LOP)',
          'Deducted from basic pay',
          '4',
          '3,333.33',
        ]) {
          expect(inCard(text), findsOneWidget, reason: text);
        }
      });

      testWidgets('is highlighted, not drawn like a plain card', (
        tester,
      ) async {
        await openDetail(tester, workings(), height: 2400);

        final adjustments = tester.widget<AppCard>(card);
        expect(adjustments.background, AppColors.warningBg);
        expect(adjustments.borderColor, AppColors.warningBorder);
      });

      testWidgets('sits between the earnings and the deductions', (
        tester,
      ) async {
        await openDetail(tester, workings(), height: 2400);

        final y = tester.getTopLeft(card).dy;
        expect(top(tester, 'House Rent Allowance'), lessThan(y));
        expect(y, lessThan(top(tester, 'Social Security')));
      });

      testWidgets('is not also listed as a deduction', (tester) async {
        await openDetail(tester, workings(), height: 2400);

        expect(find.text('Loss of pay'), findsNothing);
        expect(find.text('3,333.33'), findsOneWidget);
      });

      testWidgets('is left out when there was none', (tester) async {
        await openDetail(tester, workings(lossOfPay: 0), height: 2400);

        expect(card, findsNothing);
        expect(find.text('Loss of pay'), findsNothing);
      });
    });

    group('loss of pay as a deduction of its own', () {
      testWidgets('is a row in the deductions, with no adjustment card', (
        tester,
      ) async {
        await openDetail(tester, workings(lossInBasic: false), height: 2400);

        expect(find.byKey(const Key('salaryAdjustments')), findsNothing);
        expect(find.text('Loss of pay'), findsOneWidget);
        expect(find.text('3,333.33'), findsOneWidget);
        expect(
          top(tester, 'Loss of pay'),
          lessThan(top(tester, 'Social Security')),
        );
      });
    });

    testWidgets('an hourly contract shows its rate, not a basic pay', (
      tester,
    ) async {
      await openDetail(tester, workings(hourly: true), height: 2400);

      expect(find.text('Hourly rate'), findsOneWidget);
      expect(find.text('Actual basic pay'), findsNothing);
    });

    testWidgets('partially paid days show when there are some', (tester) async {
      await openDetail(tester, workings(partialPayDays: 2), height: 2400);
      expect(find.text('Partially paid days'), findsOneWidget);
    });

    testWidgets('and stay out of the way when there are none', (tester) async {
      await openDetail(tester, workings(), height: 2400);
      expect(find.text('Partially paid days'), findsNothing);
    });

    testWidgets('no loss of pay row when the server did not send it', (
      tester,
    ) async {
      await openDetail(tester, workings(lossOfPay: null), height: 2400);

      expect(find.text('Loss of pay'), findsNothing);
      expect(find.text('Social Security'), findsOneWidget);
    });
  });
}
