/// The attach-a-file row used by the leave and reimbursement forms.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/attachment.dart';
import 'package:horilla_mobile/core/theme/app_theme.dart';
import 'package:horilla_mobile/shared/attachment_picker.dart';
import 'package:horilla_mobile/shared/widgets/attachment_field.dart';

/// Hands back whatever the test set up; the real one opens the device's files.
class _FakePicker implements AttachmentPicker {
  _FakePicker({this.result, this.fails = false});

  final PickedAttachment? result;
  final bool fails;
  int opened = 0;

  @override
  Future<PickedAttachment?> pick() async {
    opened++;
    if (fails) throw Exception('no access');
    return result;
  }
}

PickedAttachment file(String name, {int size = 3}) =>
    PickedAttachment(name: name, bytes: Uint8List(size));

/// Holds the chosen file the way a form would, so taps change what shows.
class _Host extends StatefulWidget {
  const _Host({required this.required, this.error, this.initial, this.log});

  final bool required;
  final String? error;
  final PickedAttachment? initial;
  final List<PickedAttachment?>? log;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  PickedAttachment? _file;

  @override
  void initState() {
    super.initState();
    _file = widget.initial;
  }

  @override
  Widget build(BuildContext context) => AttachmentField(
    file: _file,
    required: widget.required,
    error: widget.error,
    onChanged: (value) {
      widget.log?.add(value);
      setState(() => _file = value);
    },
  );
}

Future<void> _pumpField(
  WidgetTester tester, {
  required _FakePicker picker,
  bool required = false,
  String? error,
  PickedAttachment? initial,
  List<PickedAttachment?>? log,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [attachmentPickerProvider.overrideWithValue(picker)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: _Host(
              required: required,
              error: error,
              initial: initial,
              log: log,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('says whether the file is optional or required', (tester) async {
    await _pumpField(tester, picker: _FakePicker());
    // The eyebrow label is drawn in capitals.
    expect(find.text('ATTACHMENT · OPTIONAL'), findsOneWidget);
    expect(find.text('Add a photo or PDF'), findsOneWidget);

    await _pumpField(tester, picker: _FakePicker(), required: true);
    expect(find.text('ATTACHMENT · REQUIRED'), findsOneWidget);
  });

  testWidgets('choosing a file shows its name', (tester) async {
    final log = <PickedAttachment?>[];
    await _pumpField(
      tester,
      picker: _FakePicker(result: file('certificate.pdf')),
      log: log,
    );

    await tester.tap(find.text('Add a photo or PDF'));
    await tester.pump();

    expect(find.text('certificate.pdf'), findsOneWidget);
    expect(log.single!.name, 'certificate.pdf');
  });

  testWidgets('backing out of the chooser changes nothing', (tester) async {
    final log = <PickedAttachment?>[];
    final picker = _FakePicker();
    await _pumpField(tester, picker: picker, log: log);

    await tester.tap(find.text('Add a photo or PDF'));
    await tester.pump();

    expect(picker.opened, 1);
    expect(log, isEmpty);
    expect(find.text('Add a photo or PDF'), findsOneWidget);
  });

  testWidgets('a file over the limit is refused with a reason', (tester) async {
    final log = <PickedAttachment?>[];
    await _pumpField(
      tester,
      picker: _FakePicker(
        result: file('scan.pdf', size: PickedAttachment.maxBytes + 1),
      ),
      log: log,
    );

    await tester.tap(find.text('Add a photo or PDF'));
    await tester.pump();

    expect(
      find.text('That file is over 10 MB. Choose a smaller one.'),
      findsOneWidget,
    );
    expect(log, isEmpty, reason: 'the big file must not be kept');
  });

  testWidgets('a file exactly at the limit is accepted', (tester) async {
    final log = <PickedAttachment?>[];
    await _pumpField(
      tester,
      picker: _FakePicker(
        result: file('scan.pdf', size: PickedAttachment.maxBytes),
      ),
      log: log,
    );

    await tester.tap(find.text('Add a photo or PDF'));
    await tester.pump();

    expect(log.single!.name, 'scan.pdf');
  });

  testWidgets('a chooser that fails says so instead of crashing', (
    tester,
  ) async {
    await _pumpField(tester, picker: _FakePicker(fails: true));

    await tester.tap(find.text('Add a photo or PDF'));
    await tester.pump();

    expect(find.text('Could not open your files.'), findsOneWidget);
  });

  testWidgets('the cross drops the file and clears an earlier problem', (
    tester,
  ) async {
    final log = <PickedAttachment?>[];
    await _pumpField(
      tester,
      picker: _FakePicker(),
      initial: file('certificate.pdf'),
      log: log,
    );
    expect(find.text('certificate.pdf'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();

    expect(log.single, isNull);
    expect(find.text('Add a photo or PDF'), findsOneWidget);
  });

  testWidgets("the server's message for the field is shown", (tester) async {
    await _pumpField(
      tester,
      picker: _FakePicker(),
      error: 'This leave type needs a document.',
    );

    expect(find.text('This leave type needs a document.'), findsOneWidget);
  });

  testWidgets('the cross clears the 44pt minimum', (tester) async {
    await _pumpField(
      tester,
      picker: _FakePicker(),
      initial: file('certificate.pdf'),
    );

    final size = tester.getSize(
      find.ancestor(
        of: find.byIcon(Icons.close),
        matching: find.byType(SizedBox),
      ).first,
    );
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });
}
