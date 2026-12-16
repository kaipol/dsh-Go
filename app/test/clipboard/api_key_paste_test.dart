import 'dart:async';

import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/onboarding/api_key_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';
import 'fake_paste.dart';

void main() {
  Future<void> pump(WidgetTester tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const ApiKeyPage(onboarding: false),
        brightness: Brightness.light,
        overrides: [settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true)))],
      ),
    );
    await tester.pump();
  }

  Future<void> tapPaste(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, '粘贴'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  TextEditingValue value(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.value;

  testWidgets('paste removes whitespace and puts the cursor at the end', (tester) async {
    final paste = FakePaste(tester, text: ' sk-a b\n');
    await pump(tester);
    await tapPaste(tester);
    expect(value(tester).text, 'sk-ab');
    expect(value(tester).selection, const TextSelection.collapsed(offset: 5));
    expect(paste.reads, 1);
  });

  for (final text in [null, ' \n']) {
    testWidgets('an ${text == null ? 'empty' : 'all-whitespace'} clipboard leaves the key empty', (tester) async {
      final paste = FakePaste(tester, text: text);
      await pump(tester);
      await tapPaste(tester);
      expect(value(tester).text, isEmpty);
      expect(paste.reads, 1);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('a clipboard reply after leaving the page is ignored', (tester) async {
    final gate = Completer<void>();
    final paste = FakePaste(tester, text: 'late', waitFor: gate.future);
    await pump(tester);
    await tapPaste(tester);
    expect(paste.reads, 1);
    await tester.pumpWidget(const SizedBox());
    gate.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
