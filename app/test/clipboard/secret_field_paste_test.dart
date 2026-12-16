import 'package:dsh_app/ui/engine_settings/field_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';
import 'fake_paste.dart';

void main() {
  Future<void> pump(WidgetTester tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: SecretFieldSheet(
            title: 'Key',
            configured: false,
            writable: true,
            onSave: (_) async {},
            onClear: () async {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tapPaste(WidgetTester tester) async {
    await tester.tap(find.byTooltip('粘贴'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  String field(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('paste strips whitespace', (tester) async {
    final paste = FakePaste(tester, text: ' a b\n');
    await pump(tester);
    await tapPaste(tester);
    expect(field(tester), 'ab');
    expect(paste.reads, 1);
  });

  testWidgets('a clipboard failure shows in the sheet until a successful retry', (tester) async {
    final paste = FakePaste(tester, text: 'ab', failed: true);
    await pump(tester);
    await tapPaste(tester);
    const text = '读不到剪贴板，请重试或手动输入';
    expect(find.text(text), findsOneWidget);
    expect(field(tester), isEmpty);
    paste.failed = false;
    await tapPaste(tester);
    expect(find.text(text), findsNothing);
    expect(field(tester), 'ab');
  });

  testWidgets('an empty clipboard leaves the field alone without a notice', (tester) async {
    FakePaste(tester);
    await pump(tester);
    await tapPaste(tester);
    expect(field(tester), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });
}
