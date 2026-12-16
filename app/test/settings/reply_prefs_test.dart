import 'package:dsh_app/runtime/guest_fs.dart';
import 'package:dsh_app/ui/settings/reply_prefs_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';
import '../support/fake_engine.dart' show tempGuest, writeGuest;

void main() {
  test('personal preferences round-trip and clearing leaves managed instructions intact', () async {
    final fs = tempGuest();
    addTearDown(() => fs.root.parent.deleteSync(recursive: true));
    const managed = '$managedAgentsMarker -->\nmanaged';
    const managedPath = '${GuestFs.dshHome}/AGENTS.md';
    writeGuest(fs, managedPath, managed);
    const text = '回答用中文。\n保留空行。\n';
    await fs.writeImportedAgentsMd(text);
    expect(await fs.readImportedAgentsMd(), text);
    expect(await fs.readUserAgentsMd(), text);
    await fs.deleteImportedAgentsMd();
    expect(fs.file(GuestFs.importedAgentsMd).existsSync(), isFalse);
    expect(fs.file(managedPath).readAsStringSync(), managed);
    expect(await fs.readUserAgentsMd(), isNull);
  });

  testWidgets('save is disabled until edited, saves exactly and returns', (tester) async {
    final fs = tempGuest();
    addTearDown(() => fs.root.parent.deleteSync(recursive: true));
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [guestFsProvider.overrideWith((ref) async => fs)],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReplyPrefsPage())),
              child: const Text('打开偏好'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开偏好'));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('reply-prefs-save'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    const text = '用中文回答。\n\n保留空行。\n';
    await tester.enterText(find.byKey(const ValueKey('reply-prefs-input')), text);
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyPrefsPage), findsNothing);
    expect(await fs.readImportedAgentsMd(), text);
    expect(find.text('已保存'), findsOneWidget);
  });

  for (final text in ['', '用中文回答。\n我主要写 Flutter。']) {
    goldenBoth(
      'reply_prefs_${text.isEmpty ? 'empty' : 'filled'}',
      () => const ReplyPrefsPage(),
      overrides: () {
        final fs = tempGuest();
        addTearDown(() => fs.root.parent.deleteSync(recursive: true));
        if (text.isNotEmpty) writeGuest(fs, GuestFs.importedAgentsMd, text);
        return [guestFsProvider.overrideWith((ref) async => fs)];
      },
    );
  }
}
