import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The router's shape around the roster: a child of the Time branch that sits
/// on the root navigator and is opened with push. Back must return to the tab
/// it was opened from, not to Time.
void main() {
  testWidgets('Back from the roster returns to the screen that opened it', (
    tester,
  ) async {
    final rootKey = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: rootKey,
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => shell,
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/home',
                  builder: (context, state) => Scaffold(
                    body: TextButton(
                      onPressed: () => context.push('/time/roster'),
                      child: const Text('home'),
                    ),
                  ),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/time',
                  builder: (context, state) => const Scaffold(body: Text('time')),
                  routes: [
                    GoRoute(
                      path: 'roster',
                      parentNavigatorKey: rootKey,
                      builder: (context, state) => Scaffold(
                        body: TextButton(
                          onPressed: () => context.canPop()
                              ? context.pop()
                              : context.go('/time'),
                          child: const Text('roster'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('home'));
    await tester.pumpAndSettle();
    expect(find.text('roster'), findsOneWidget);

    await tester.tap(find.text('roster'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(find.text('time'), findsNothing);
  });
}
