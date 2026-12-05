/// The colleague sheet is the same shape wherever it opens from.
///
/// Team opens it without an email (its rows carry none), Directory with one.
/// Without the email button the sheet used to shrink to its longest line.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/employee/data/employee_models.dart';
import 'package:horilla_mobile/features/employee/ui/profile_sheet.dart';

Future<double> _sheetWidth(WidgetTester tester, DirectoryEntry person) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showProfileSheet(context, person),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  // The sheet's own surface: the BottomSheet box is always full width, the
  // white Material inside it is what shrank.
  final surface = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byType(Material),
  );
  return tester.getSize(surface.first).width;
}

/// A phone: narrower than the 640 px cap Material puts on a sheet.
const _phone = Size(360, 800);

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = _phone;
    view.devicePixelRatio = 1;
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });

  testWidgets('from Team, with no email, the sheet spans the screen', (
    tester,
  ) async {
    final width = await _sheetWidth(
      tester,
      const DirectoryEntry(
        id: 1,
        firstName: 'Oliver Hughes',
        lastName: '',
        jobPosition: 'Financial Analyst',
      ),
    );
    expect(width, _phone.width);
  });

  testWidgets('from Directory, with an email, it spans the screen too', (
    tester,
  ) async {
    final width = await _sheetWidth(
      tester,
      const DirectoryEntry(
        id: 2,
        firstName: 'Anna',
        lastName: 'Schneider',
        jobPosition: 'Software Engineer',
        email: 'anna@example.com',
      ),
    );
    expect(width, _phone.width);
  });
}
