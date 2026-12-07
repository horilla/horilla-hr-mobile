/// A screen opened again shows what the server holds now, not the first answer.
///
/// Leave approved or a payslip generated while the app sat open used to stay
/// "Pending" and "No payslips yet" until someone pulled to refresh.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/leave/data/leave_api.dart';
import 'package:horilla_mobile/features/leave/data/leave_models.dart';
import 'package:horilla_mobile/features/leave/ui/leave_screen.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_api.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_models.dart';
import 'package:horilla_mobile/features/payroll/ui/payslips_screen.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';

Future<void> open(
  WidgetTester tester,
  ProviderContainer container,
  String location,
  Widget screen,
) async {
  tester.view.physicalSize = const Size(402 * 3, 874 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: '/time', builder: (_, _) => const SizedBox()),
      GoRoute(path: '/home', builder: (_, _) => const SizedBox()),
      GoRoute(path: location, builder: (_, _) => screen),
    ],
  );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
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
  await tester.pump(const Duration(milliseconds: 50));
}

LeaveOverview leaveWith(LeaveStatus status) => LeaveOverview(
  balances: const [],
  requests: [
    LeaveRequestSummary(
      id: 1,
      type: const LeaveType(id: 1, name: 'Sick Leave'),
      startDate: DateTime(2026, 12, 8),
      endDate: DateTime(2026, 12, 9),
      status: status,
      requestedDays: 2,
    ),
  ],
  holidays: const [],
);

/// The payslip list, answering from whatever the test sets up.
class _FakePayslips extends PayslipsController {
  _FakePayslips(this.load);

  final Future<List<PayslipSummary>> Function() load;

  @override
  Future<PayslipList> build() async =>
      PayslipList(items: await load(), hasMore: false);
}

PayslipSummary payslip() => PayslipSummary(
  id: 1,
  startDate: DateTime(2026, 12, 1),
  endDate: DateTime(2026, 12, 5),
  netPay: 3663,
  grossPay: 4122,
  deduction: 459,
);

void main() {
  group('leave', () {
    testWidgets('approved since the last visit shows as approved', (
      tester,
    ) async {
      var status = LeaveStatus.requested;
      var loads = 0;
      final container = ProviderContainer(
        overrides: [
          leaveOverviewProvider.overrideWith((ref) async {
            loads++;
            return leaveWith(status);
          }),
        ],
      );
      addTearDown(container.dispose);

      // An earlier visit loaded it while the request was still waiting.
      await container.read(leaveOverviewProvider.future);
      status = LeaveStatus.approved;

      await open(tester, container, '/time/leave', const LeaveScreen());

      expect(find.text('APPROVED'), findsOneWidget);
      expect(find.text('PENDING'), findsNothing);
      expect(loads, 2);
    });

    testWidgets('the first visit fetches once, not twice', (tester) async {
      var loads = 0;
      final container = ProviderContainer(
        overrides: [
          leaveOverviewProvider.overrideWith((ref) async {
            loads++;
            return leaveWith(LeaveStatus.requested);
          }),
        ],
      );
      addTearDown(container.dispose);

      await open(tester, container, '/time/leave', const LeaveScreen());

      expect(find.text('PENDING'), findsOneWidget);
      expect(loads, 1);
    });
  });

  group('payslips', () {
    testWidgets('one generated since the last visit now appears', (
      tester,
    ) async {
      var generated = false;
      var loads = 0;
      final container = ProviderContainer(
        overrides: [
          payslipsProvider.overrideWith(
            () => _FakePayslips(() async {
              loads++;
              return generated ? [payslip()] : <PayslipSummary>[];
            }),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(payslipsProvider.future);
      generated = true;

      await open(tester, container, '/requests/payslips', const PayslipsScreen());

      expect(find.text('NO PAYSLIPS YET'), findsNothing);
      expect(loads, 2);
    });

    testWidgets('with none yet, says so', (tester) async {
      final container = ProviderContainer(
        overrides: [
          payslipsProvider.overrideWith(
            () => _FakePayslips(() async => <PayslipSummary>[]),
          ),
        ],
      );
      addTearDown(container.dispose);

      await open(tester, container, '/requests/payslips', const PayslipsScreen());

      expect(find.text('NO PAYSLIPS YET'), findsOneWidget);
    });
  });
}
