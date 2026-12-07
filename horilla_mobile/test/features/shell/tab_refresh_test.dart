/// Opening a tab reloads its data, however recently it was last loaded.
///
/// Leave approved on the web used to leave the balance on the old number until
/// the tab had been left for half a minute, or the page reloaded by hand.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/router/app_router.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/leave/data/leave_api.dart';
import 'package:horilla_mobile/features/leave/data/leave_models.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';
import 'package:horilla_mobile/shared/widgets/app_bottom_nav.dart';

Future<void> tapTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppBottomNav),
      matching: find.bySemanticsLabel(label),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('every visit to the Time tab loads the leave balances again', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var loads = 0;
    final container = ProviderContainer(
      overrides: [
        leaveOverviewProvider.overrideWith((ref) async {
          loads++;
          return const LeaveOverview(balances: [], requests: [], holidays: []);
        }),
      ],
    );
    addTearDown(container.dispose);
    // Something on screen is showing the balances, as the Leave page does.
    container.listen(leaveOverviewProvider, (_, _) {});
    await container.read(leaveOverviewProvider.future);
    expect(loads, 1);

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
          routerConfig: buildRouter(initialLocation: '/home'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tapTab(tester, 'Time');
    expect(loads, 2, reason: 'opened straight after it was loaded');

    await tapTab(tester, 'Home');
    await tapTab(tester, 'Time');
    expect(loads, 3, reason: 'and again on the next visit');

    handle.dispose();
  });
}
