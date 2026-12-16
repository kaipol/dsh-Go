import 'dart:convert';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/compose_inbox.dart';
import 'package:dsh_app/state/composer_insert.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/zcode/zcode_handoff.dart';
import 'package:dsh_app/ui/zcode/zcode_handoff_actions.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only the latest user turn and completed public replies travel', () {
    final items = <ChatItem>[
      UserChatItem(seq: 1, time: DateTime.utc(2026), text: 'old', images: const [], files: const []),
      UserChatItem(seq: 2, time: DateTime.utc(2026), text: 'fix tests', images: const [], files: const []),
      const AssistantChatItem(id: 'a3', text: 'done', reasoning: 'internal'),
      const AssistantChatItem(id: 'a4', text: 'partial', reasoning: '', interrupted: true),
      const AssistantChatItem(id: 'a5', text: 'draft', reasoning: '', streaming: true),
    ];
    expect(latestDshTurn(items, user: 'User', assistant: 'DSH'), 'User\nfix tests\n\nDSH\ndone');
    items.add(UserChatItem(seq: 6, time: DateTime.utc(2026), text: 'job', images: const [], files: const [], sourceKind: 'tool-jobs'));
    expect(latestDshTurn(items, user: 'User', assistant: 'DSH'), isEmpty);
  });

  test('workspace URLs and recognized secret fields are removed from selected text', () {
    final value = decodeZCodeSelection(jsonEncode('line 1\nhttps://zcode.z.ai/remote/v4/example#private\npassword=example'));
    expect(value, startsWith('line 1\n'));
    expect(value, isNot(contains('example')));
    expect(value, isNot(contains('private')));
    expect(decodeZCodeSelection(false), isEmpty);
  });

  late ProviderContainer container;
  late Object document;
  late List<String> inserted;
  Future<void> pump(WidgetTester tester, {String selected = 'check the patch'}) async {
    container = ProviderContainer();
    addTearDown(container.dispose);
    document = Object();
    inserted = [];
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(body: ZCodeHandoffActions(
          page: () => document,
          readSelection: () async => selected,
          insertDraft: (text) async { inserted.add(text); return true; },
        )),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('cancel and an empty page selection leave both drafts untouched', (tester) async {
    await pump(tester, selected: '');
    await tap(tester, find.byTooltip(appL10n.zcodeHandoffToPhone));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await tap(tester, find.text(appL10n.commonCancel));
    expect(container.read(composeInboxProvider), isEmpty);
    expect(container.read(composerInsertProvider), isNull);
    expect(inserted, isEmpty);
  });

  testWidgets('only a reviewed selection enters the new-chat draft', (tester) async {
    await pump(tester);
    await tap(tester, find.byTooltip(appL10n.zcodeHandoffToPhone));
    expect(container.read(composeInboxProvider), isEmpty);
    await tester.enterText(find.byType(TextField), 'revised');
    await tap(tester, find.text(appL10n.commonNewChat));
    expect(container.read(composeInboxProvider).single.text, '${appL10n.zcodeHandoffSource}\nrevised');
    expect(container.read(composerInsertProvider), isNull);
  });

  testWidgets('an existing DSH conversation receives an insert, not a new chat', (tester) async {
    await pump(tester);
    container.read(currentSessionProvider.notifier).select('existing');
    await tap(tester, find.byTooltip(appL10n.zcodeHandoffToPhone));
    await tap(tester, find.text(appL10n.catalogCurrentChat));
    expect(container.read(composerInsertProvider)?.sessionId, 'existing');
    expect(container.read(composerInsertProvider)?.token, endsWith('check the patch'));
    expect(container.read(composeInboxProvider), isEmpty);
  });

  for (final change in ['page', 'host', 'session']) {
    testWidgets('changing the $change while reviewing cancels delivery', (tester) async {
      await pump(tester);
      await tap(tester, find.byTooltip(appL10n.zcodeHandoffToPhone));
      switch (change) {
        case 'page': document = Object();
        case 'host': container.read(activeHostProvider.notifier).select(HostRef.ssh('other'));
        case 'session': container.read(currentSessionProvider.notifier).select('other');
      }
      await tap(tester, find.text(appL10n.commonNewChat));
      expect(container.read(composeInboxProvider), isEmpty);
      expect(container.read(composerInsertProvider), isNull);
    });
  }

  testWidgets('the editor receives only explicitly confirmed text', (tester) async {
    await pump(tester);
    await tap(tester, find.byTooltip(appL10n.zcodeHandoffToDesktop));
    await tester.enterText(find.byType(TextField), 'please check\nline 2');
    await tester.pump();
    expect(inserted, isEmpty);
    await tap(tester, find.text(appL10n.zcodeHandoffInsert));
    expect(inserted, ['please check\nline 2']);
  });
}
