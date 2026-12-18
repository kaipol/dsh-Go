import 'package:dsh_app/state/onboarding_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/account/account_page.dart';
import 'package:dsh_app/ui/onboarding/api_key_page.dart';
import 'package:dsh_app/ui/onboarding/connect_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('onboarding offers API Key and other providers, not DeepSeek account sign-in', (tester) async {
    usePhoneSurface(tester);
    var done = 0;
    await tester.pumpWidget(accountApp(home: ConnectPage(onDone: () => done++), overrides: accountOverrides()));
    await _settle(tester);

    expect(find.text('用 DeepSeek 账号登录'), findsNothing);
    expect(find.text('使用 API Key'), findsOneWidget);
    expect(find.text('其他服务商'), findsOneWidget);
    expect(find.text('稍后设置'), findsOneWidget);

    await tester.tap(find.text('使用 API Key'));
    await _settle(tester);
    expect(find.byType(ApiKeyPage), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'sk-0123456789abcdef0123456789');
    await tester.tap(find.text('保存并继续'));
    await _settle(tester);
    expect(_containerOf(tester).read(settingsProvider).hasApiKey, isTrue);
    expect(done, 1);
  });

  testWidgets('later setup keeps onboarding skippable without account sign-in', (tester) async {
    usePhoneSurface(tester);
    var done = 0;
    await tester.pumpWidget(accountApp(home: ConnectPage(onDone: () => done++), overrides: accountOverrides()));
    await _settle(tester);
    await tester.tap(find.text('稍后设置'));
    await _settle(tester);
    expect(done, 1);
    expect(_containerOf(tester).read(onboardingPrefsProvider).keySkipped, isTrue);
  });

  testWidgets('account settings page contains API Key management only', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(accountApp(home: const AccountPage(), overrides: accountOverrides()));
    await _settle(tester);

    expect(find.text('DeepSeek API Key'), findsOneWidget);
    expect(find.text('用 DeepSeek 账号登录'), findsNothing);
    await tester.tap(find.text('DeepSeek API Key'));
    await _settle(tester);
    expect(find.byType(ApiKeyPage), findsOneWidget);
  });
}

ProviderContainer _containerOf(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(ConnectPage)));
