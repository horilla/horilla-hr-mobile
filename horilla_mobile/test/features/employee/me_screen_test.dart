/// The Me screen's note for older servers.
///
/// On a compat-mode server (Horilla 1, and 2.0-2.1.7) a few things behave
/// differently. The note saying so must appear there, and only there.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/server_mode.dart';
import 'package:horilla_mobile/core/auth/biometric_lock.dart';
import 'package:horilla_mobile/core/auth/session.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/features/auth/data/auth_models.dart';
import 'package:horilla_mobile/features/employee/ui/me_screen.dart';
import 'package:horilla_mobile/features/facedetection/data/face_models.dart';
import 'package:horilla_mobile/features/facedetection/data/facedetection_api.dart';
import 'package:horilla_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Fixed extends SessionController {
  _Fixed(this.mode);
  final ServerMode mode;

  @override
  Session? build() => Session(
    host: 'https://hr.example.com',
    user: const SignedInUser(id: 7, fullName: 'Abigail Roberts'),
    capabilities: Capabilities.empty,
    isCleartext: false,
    geoFencingEnabled: false,
    faceDetectionEnabled: false,
    mode: mode,
  );
}

Future<void> _pump(
  WidgetTester tester,
  ServerMode mode, {
  FaceStatus face = FaceStatus.off,
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  tester.view.physicalSize = const Size(402 * 3, 874 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => _Fixed(mode)),
        biometricAvailableProvider.overrideWith((ref) async => false),
        faceStatusProvider.overrideWith((ref) async => face),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        localizationsDelegates: const [
          AppL10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppL10n.supportedLocales,
        home: const MeScreen(),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  final note = find.textContaining('older Horilla release');

  testWidgets('an older server is named, with what differs', (tester) async {
    await _pump(tester, ServerMode.compat);
    expect(note, findsOneWidget);
    expect(find.textContaining('rejected on the web'), findsOneWidget);
  });

  testWidgets('face registration is hidden when face detection is off', (
    tester,
  ) async {
    await _pump(tester, ServerMode.full);
    expect(find.text('Face Registration'), findsNothing);
  });

  testWidgets('face registration shows where the person stands when it is on', (
    tester,
  ) async {
    await _pump(
      tester,
      ServerMode.full,
      face: const FaceStatus(enabled: true, statusLabel: 'Not Registered'),
    );
    await tester.pump();
    expect(find.text('Face Registration'), findsOneWidget);
    expect(find.text('Not Registered'), findsOneWidget);
    expect(find.text('Face Registration Requests'), findsNothing);
  });

  testWidgets(
    'a manager sees the registration requests when approval is by request',
    (tester) async {
      await _pump(
        tester,
        ServerMode.full,
        face: const FaceStatus(
          enabled: true,
          authorizationRequired: true,
          authorizationMethod: 'request',
          canAuthorize: true,
        ),
      );
      await tester.pump();
      expect(find.text('Face Registration Requests'), findsOneWidget);
    },
  );

  testWidgets('a current server shows no such note', (tester) async {
    await _pump(tester, ServerMode.full);
    expect(note, findsNothing);
  });
}
