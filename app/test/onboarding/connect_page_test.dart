import 'package:dsh_app/state/onboarding_state.dart';
import 'package:dsh_app/ui/onboarding/connect_page.dart';
import 'package:dsh_app/ui/providers/provider_form_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../account/support.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the model step offers a custom provider and no API key entry', (tester) async {
    usePhoneSurface(tester);
    var done = 0;
    await tester.pumpWidget(accountApp(home: ConnectPage(onDone: () => done++), overrides: accountOverrides()));
    await _settle(tester);

    expect(find.text('添加渠道'), findsOneWidget);
    expect(find.text('稍后设置'), findsOneWidget);
    expect(find.textContaining('API Key'), findsNothing);
    expect(find.textContaining('账号'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '添加渠道'));
    await _settle(tester);
    expect(find.byType(ProviderFormPage), findsOneWidget);
    expect(done, 0);
  });

  testWidgets('later setup finishes the step and keeps onboarding skippable', (tester) async {
    usePhoneSurface(tester);
    var done = 0;
    await tester.pumpWidget(accountApp(home: ConnectPage(onDone: () => done++), overrides: accountOverrides()));
    await _settle(tester);
    await tester.tap(find.text('稍后设置'));
    await _settle(tester);
    expect(done, 1);
    expect(_containerOf(tester).read(onboardingPrefsProvider).keySkipped, isTrue);
  });
}

ProviderContainer _containerOf(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(ConnectPage)));
