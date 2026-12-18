import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/facedetection/data/face_models.dart';
import 'package:horilla_mobile/features/facedetection/data/facedetection_api.dart';
import 'package:horilla_mobile/features/facedetection/ui/face_registration_screen.dart';

void main() {
  Future<void> show(WidgetTester tester, FaceStatus status) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [faceStatusProvider.overrideWith((ref) async => status)],
        child: const MaterialApp(home: FaceRegistrationScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  FaceStatus status({
    bool canRegister = false,
    String method = 'assisted',
    FaceRegistration registration = FaceRegistration.notRegistered,
  }) => FaceStatus(
    enabled: true,
    required: true,
    canRegister: canRegister,
    authorizationRequired: true,
    authorizationMethod: method,
    registration: registration,
  );

  testWidgets('a server with face detection off says so', (tester) async {
    await show(tester, FaceStatus.off);
    expect(find.textContaining('Not Turned On'), findsOneWidget);
  });

  testWidgets('scan first: a manager verifies after the scan', (tester) async {
    await show(tester, status(canRegister: true));
    expect(find.text('Start Face Registration'), findsOneWidget);
    expect(find.textContaining('Scan Your Face First'), findsOneWidget);
  });

  testWidgets('approval request: the scan is the request', (tester) async {
    await show(tester, status(canRegister: true, method: 'request'));
    expect(find.text('Request Registration'), findsNothing);
    expect(find.textContaining('Automatically'), findsOneWidget);
  });

  testWidgets('a sent request waits for the manager', (tester) async {
    await show(
      tester,
      status(
        canRegister: true,
        method: 'request',
        registration: FaceRegistration.requested,
      ),
    );
    expect(find.textContaining('Was Sent To Your Manager'), findsOneWidget);
    expect(find.text('Scan Again'), findsOneWidget);
  });

  testWidgets('an older server still gets its request button', (tester) async {
    await show(tester, status(method: 'request'));
    expect(find.text('Request Registration'), findsOneWidget);
  });

  testWidgets('an older server still gets its manager sign-in first', (
    tester,
  ) async {
    await show(tester, status());
    expect(find.text('Sign In A Manager'), findsOneWidget);
    expect(find.text('Start Face Registration'), findsNothing);
  });
}
