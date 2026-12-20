import 'dart:convert';

import 'package:dsh_app/state/remote_pairing_state.dart';
import 'package:dsh_app/ui/remote/pairing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

final _link = Uri(
  scheme: 'dshgo',
  host: 'pair',
  queryParameters: {
    'v': '1',
    'k': base64UrlEncode(List<int>.filled(32, 0)).replaceAll('=', ''),
    's': 'AQIDBA',
    'n': 'Studio Mac',
    'a': '192.168.1.20:47115',
  },
).toString();

void main() {
  test('a computer pairing link opens confirmation without a DSH Remote account', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(remotePairingProvider, (_, _) {}, fireImmediately: true);
    final flow = container.read(remotePairingProvider.notifier);

    await flow.submitComputerLink(_link);

    final state = container.read(remotePairingProvider);
    expect(state.step, PairingStep.confirming);
    expect(state.link?.name, 'Studio Mac');
    expect(state.link?.addresses, ['192.168.1.20:47115']);
  });

  testWidgets('the direct computer pairing page accepts a link while signed out', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const RemotePairingPage()));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), _link);
    await tester.pump();
    await tester.tap(find.text('继续'));
    await tester.pumpAndSettle();

    expect(find.text('要连接这台电脑吗？'), findsOneWidget);
    expect(find.textContaining('Studio Mac'), findsOneWidget);
    expect(find.text('192.168.1.20:47115'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid text reports a computer-link error', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const RemotePairingPage()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not a pairing link');
    await tester.pump();
    await tester.tap(find.text('继续'));
    await tester.pumpAndSettle();

    expect(find.text('这不是电脑的配对链接。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
