/// Signing out keeps the server for next time, and nothing one person fetched
/// is shown to the next person who signs in.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/auth/last_host_store.dart';
import 'package:horilla_mobile/core/auth/session.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/auth/data/auth_models.dart';
import 'package:horilla_mobile/features/auth/ui/sign_in_screen.dart';
import 'package:horilla_mobile/features/home/data/home_api.dart';
import 'package:horilla_mobile/features/home/data/home_models.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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

/// Answers with whoever is "signed in" at the moment it is asked.
class _HomeOf implements HomeApi {
  String name = 'First Person';
  int calls = 0;

  @override
  Future<HomeData> fetch() async {
    calls++;
    return HomeData.fromJson({
      'employee': {'id': 1, 'full_name': name},
    });
  }
}

Widget _app(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    theme: buildAppTheme(),
    localizationsDelegates: const [
      AppL10n.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppL10n.supportedLocales,
    home: const SignInScreen(),
  ),
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('the last server is remembered', () {
    test('what was written is read back', () async {
      final store = LastHostStore();
      expect(await store.read(), isNull);
      await store.write('http://localhost:8011');
      expect(await store.read(), 'http://localhost:8011');
    });

    test('signing out keeps it', () async {
      final container = ProviderContainer(
        overrides: [sessionProvider.overrideWith(_SignedIn.new)],
      );
      addTearDown(container.dispose);
      await container
          .read(lastHostStoreProvider)
          .write('http://localhost:8011');

      await container.read(sessionProvider.notifier).signOut();

      expect(container.read(sessionProvider), isNull);
      expect(
        await container.read(lastHostStoreProvider).read(),
        'http://localhost:8011',
      );
    });

    testWidgets('the sign-in screen opens on it instead of the demo', (
      tester,
    ) async {
      await LastHostStore().write('http://localhost:8011');
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(_app(container));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('localhost'), findsWidgets);
      expect(find.textContaining('hr.demo.horilla.com'), findsNothing);
    });

    testWidgets('with none stored it still opens on the demo', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(_app(container));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('hr.demo.horilla.com'), findsOneWidget);
    });
  });

  group('a new sign-in shows the new person, not the previous one', () {
    testWidgets('Home is fetched again after signing out', (tester) async {
      final api = _HomeOf();
      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith(_SignedIn.new),
          homeApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      Future<String> whoseHome() async {
        final home = await tester.runAsync(
          () => container.read(homeProvider.future),
        );
        return home!.user.fullName;
      }

      expect(await whoseHome(), 'First Person');
      expect(await whoseHome(), 'First Person');
      expect(api.calls, 1, reason: 'cached while the same person is signed in');

      await tester.runAsync(
        () => container.read(sessionProvider.notifier).signOut(),
      );
      await tester.pump(); // the frame after the screen has left
      api.name = 'Second Person';

      expect(await whoseHome(), 'Second Person');
      expect(api.calls, 2);
    });
  });
}
