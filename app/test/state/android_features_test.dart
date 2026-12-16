// Android entry points must agree across the hub, search, links and first run.

import 'package:dsh_app/links/page_links.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/remote/relay/dsh_remote_backend.dart';
import 'package:dsh_app/remote/relay/webrtc_peer.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/features_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/onboarding_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/engine/engine_screen.dart';
import 'package:dsh_app/ui/features/all_features_page.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:dsh_app/ui/features/permission_page.dart';
import 'package:dsh_app/ui/notify/background_net_host.dart';
import 'package:dsh_app/ui/onboarding/access_step.dart';
import 'package:dsh_app/ui/onboarding/connect_page.dart';
import 'package:dsh_app/ui/onboarding/runtime_setup_page.dart';
import 'package:dsh_app/ui/phone/phone_control_screen.dart';
import 'package:dsh_app/ui/phone/root_shell_page.dart';
import 'package:dsh_app/ui/plugins/native/native_taps.dart' show openNativePage;
import 'package:dsh_app/ui/safe_mode/engine_failure_card.dart';
import 'package:dsh_app/ui/settings/appearance/app_icon_picker.dart';
import 'package:dsh_app/ui/settings/appearance/appearance_page.dart';
import 'package:dsh_app/ui/settings/appearance/icon_shortcut_sheet.dart';
import 'package:dsh_app/ui/settings/appearance/launch_screen_section.dart';
import 'package:dsh_app/ui/settings/appearance/wallpaper_section.dart';
import 'package:dsh_app/ui/settings/background_guide_page.dart';
import 'package:dsh_app/ui/settings/index/spot_anchor.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/ui/settings/performance_page.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:dsh_app/ui/settings/search/settings_search_page.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/settings/system_access_page.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../onboarding/parallel_setup_support.dart';
import '../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../safe_mode/support.dart' show FakeBridge, failedAt;
import '../shell/golden_harness.dart';

final _zh = lookupL10n(AppLocale.zhCN);
final _en = lookupL10n(AppLocale.en);

List<Override> _android({RuntimeStatus status = runningStatus}) => [
  operatingSystemProvider.overrideWithValue('android'),
  activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
  hostsProvider.overrideWith(FixedHosts.new),
  localRuntimeProvider.overrideWith(() => FakeRuntime(LocalRuntimeState(loaded: true, status: status))),
  settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
];

/// A surface tall enough that a list page builds every row.
Future<void> _pump(WidgetTester tester, Widget home, {List<Override> overrides = const []}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(390 * 2, 3600 * 2);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    goldenApp(home: home, brightness: Brightness.light, overrides: [..._android(), ...overrides]),
  );
  await tester.pumpAndSettle();
}

class _NotExempt extends FakeBridge {
  @override
  Future<bool?> batteryExempt() async => false;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only Android enables Android system features', () {
    expect(androidSystemFeaturesOn('android'), isTrue);
    expect(androidSystemFeaturesOn('linux'), isFalse);
    final container = ProviderContainer(overrides: [operatingSystemProvider.overrideWithValue('android')]);
    addTearDown(container.dispose);
    expect(container.read(androidSystemFeaturesProvider), isTrue);
  });

  test('phone control includes the full set of Android settings', () {
    expect(
      SettingsIndex.on(SettingsPageId.phone).map((s) => s.id),
      unorderedEquals([
        'page:phoneAppRules',
        'page:phoneAlwaysAllow',
        'page:phoneAndroidShell',
        'page:phoneRootShell',
        'page:phoneDnd',
        'page:phoneSkills',
        'page:phoneUnlocks',
        'phone-a11y-restore',
        'phone-confirm',
        'phone-auto-collapse',
        'phone-edge-glow',
        'phone-system-island',
        'phone-return',
        'phone-background-guide',
      ]),
    );
  });

  group('settings hub', () {
    testWidgets('phone control, background and system access', (tester) async {
      await _pump(tester, const SettingsScreen());
      for (final id in ['page:phone', 'page:background', 'page:systemAccess', 'page:webSearch', 'page:privacy']) {
        expect(find.byKey(SpotKey(id)), findsOneWidget, reason: id);
      }
    });

    testWidgets('后台运行 reports the battery exemption', (tester) async {
      await _pump(tester, const SettingsScreen(), overrides: [runtimeBridgeProvider.overrideWithValue(_NotExempt())]);
      expect(
        find.descendant(of: find.byKey(const SpotKey('page:background')), matching: find.text(_zh.hubValueNeedsSetup)),
        findsOneWidget,
      );
      expect(find.text(_zh.hubValueAllowed), findsNothing);
    });
  });

  testWidgets('全部功能 includes phone control, models and the settings shortcut', (tester) async {
    await _pump(tester, const AllFeaturesPage());
    expect(find.text(_zh.phoneControlTitle), findsOneWidget);
    expect(find.text(_zh.catalogModels), findsOneWidget);
    expect(find.byKey(const ValueKey('all-settings')), findsOneWidget);
  });

  group('search', () {
    List<String> ids(String q) => [
      for (final h in searchSettings(q, spots: SettingsIndex.spots, features: featureSections, zh: _zh, en: _en))
        h.spot?.id ?? 'feature:${h.feature!.id}',
    ];

    test('on Android: found by name in both languages', () {
      expect(ids('手机操控'), contains('page:phone'));
      expect(ids('phone control'), contains('page:phone'));
      expect(ids('后台'), contains('page:background'));
      expect(ids('电池优化'), contains('page:background'));
      expect(ids('桌面图标'), contains('app-icon'));
      expect(ids('悬浮窗'), contains('page:systemAccess'));
      expect(ids('overlay'), contains('page:systemAccess'));
      expect(ids('取色'), contains('accent'));
      expect(ids('wallpaper'), contains('accent'));
      expect(ids(_zh.launchScreenTitle), contains('launch-screen'));
      expect(ids(_zh.iconShortcutRow), contains('icon-shortcut'));
      expect(ids(_zh.phoneEngineReset), contains('engine-reset'));
      expect(ids(_zh.localEnvUninstall), contains('engine-uninstall'));
    });

    testWidgets('on Android: the page offers 后台运行 and lists the page', (tester) async {
      await _pump(tester, const SettingsSearchPage());
      expect(find.text(_zh.searchSuggestBackground), findsOneWidget);
      await tester.enterText(find.byType(TextField), '手机操控');
      await tester.pumpAndSettle();
      expect(find.text('手机操控'), findsWidgets);
      expect(find.text(_zh.searchNoResults), findsNothing);
    });
  });

  group('links', () {
    test('Android links resolve to their pages or specific rows', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final resolve = container.read(pageLinkResolverProvider);
      expect(resolve('phone', null), isA<PhoneControlScreen>());
      expect(resolve('phone-root-shell', null), isA<RootShellPage>());
      expect(resolve('engine', null), isA<EngineScreen>());
      expect(resolve('background', null), isA<BackgroundGuidePage>());
      expect(resolve('system-permissions', null), isA<SystemAccessPage>());
      for (final id in ['phone-confirm', 'phone-files']) {
        expect(resolve(id, null), isA<SpotFocus>().having((w) => w.target, 'row', id));
      }
    });

    Future<void> open(WidgetTester tester, String page) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(
        goldenApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) =>
                  TextButton(onPressed: () => openNativePage(context, ref, page), child: const Text('open')),
            ),
          ),
          brightness: Brightness.light,
          overrides: _android(),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('a plugin opens phone control', (tester) async {
      await open(tester, 'phone');
      expect(find.byType(PhoneControlScreen), findsOneWidget);
    });

    testWidgets('a plugin opens the phone files permission at its row', (tester) async {
      await open(tester, 'phone-files');
      expect(find.byType(PermissionPage), findsOneWidget);
      expect(tester.widget<SpotFocus>(find.byType(SpotFocus)).target, 'phone-files');
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the shell hosts the background network warning', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: HomeShell(chatBuilder: (_) => const SizedBox.expand()),
        brightness: Brightness.light,
        overrides: _android(),
      ),
    );
    await tester.pump();
    expect(find.byType(BackgroundNetHost), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('主题 shows Android launcher options, launch screen and wallpaper', (tester) async {
    await _pump(tester, const AppearancePage());
    expect(find.byType(AppIconPicker), findsOneWidget);
    expect(find.byType(IconShortcutTile), findsOneWidget);
    expect(find.byType(LaunchScreenSection), findsOneWidget);
    expect(find.byType(ThemeModePicker), findsOneWidget);
    expect(find.byType(WallpaperSection), findsOneWidget);
  });

  testWidgets('性能 provides a refresh rate choice', (tester) async {
    await _pump(tester, const PerformancePage());
    expect(find.byKey(const ValueKey('performance-refresh-rate')), findsOneWidget);
    expect(find.byKey(const ValueKey('performance-blur')), findsOneWidget);
  });

  testWidgets('权限 includes local files and phone confirmation even when offline', (tester) async {
    await _pump(
      tester,
      const PermissionPage(),
      overrides: [
        activeConnectionProvider.overrideWithValue(const AsyncData(null)),
        permissionStateProvider.overrideWith((ref, id) => Future.error('offline')),
      ],
    );
    expect(find.text(_zh.hubPermissionPhone), findsOneWidget);
    expect(find.text(_zh.hubPermissionPhoneConfirm), findsOneWidget);
    expect(find.text(_zh.hubSettingsPhoneFiles), findsOneWidget);
  });

  group('引擎', () {
    List<Override> bridge() => [runtimeBridgeProvider.overrideWithValue(FakeBridge())];

    testWidgets('on Android: safe mode, reset and uninstall', (tester) async {
      await _pump(tester, const EngineScreen(), overrides: bridge());
      expect(find.text(_zh.phoneEngineReset), findsOneWidget);
      expect(find.text(_zh.phoneSafeAutoSettingsHint), findsOneWidget);
      expect(find.text(_zh.localEnvUninstall), findsOneWidget);
      expect(find.text(_zh.phoneSafeStartSettings), findsOneWidget);
    });

    testWidgets('on Android: 后台保活 under 更多', (tester) async {
      await _pump(tester, const EngineScreen(), overrides: bridge());
      expect(find.byKey(const SpotKey('page:background')), findsOneWidget);
    });

    final killed = RuntimeStatus(
      phase: RuntimePhase.error,
      bundledVersion: 'r4',
      installedVersion: 'r4',
      failure: RuntimeFailure(kind: FailureKind.killed, at: failedAt),
    );

    testWidgets('a killed engine offers the background guide and retry', (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(
        goldenApp(
          home: const Scaffold(body: EngineFailureCard()),
          brightness: Brightness.light,
          overrides: [
            ..._android(status: killed),
            ...bridge(),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(_zh.phoneFailureKilled), findsOneWidget);
      expect(find.text(_zh.phoneEngineKeepAlive), findsOneWidget);
      expect(find.text(_zh.commonRetry), findsOneWidget);
    });
  });

  group('first run', () {
    testWidgets('Android access options appear between appearance and connection', (tester) async {
      final rig = await pumpGate(tester);
      expect(find.bySemanticsLabel('第 1 步，共 4 步'), findsOneWidget);
      await chooseThisPhone(tester);
      expect(find.bySemanticsLabel('第 2 步，共 4 步'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '继续'));
      await frames(tester);
      expect(find.byType(AccessStepPage), findsOneWidget);
      expect(find.bySemanticsLabel('第 3 步，共 4 步'), findsOneWidget);
      expect(find.text(_zh.accessFeatureFiles), findsOneWidget);
      expect(find.text(_zh.accessFeaturePhone), findsOneWidget);
      expect(find.text(_zh.accessFeatureBackground), findsOneWidget);
      expect(rig.prefs.setupStep, SetupStep.access);

      await tester.tap(find.widgetWithText(TextButton, _zh.accessSkip));
      await frames(tester);
      expect(find.byType(ConnectPage), findsOneWidget);
      expect(find.bySemanticsLabel('第 4 步，共 4 步'), findsOneWidget);
      expect(rig.prefs.setupStep, SetupStep.connect);
    });

    testWidgets('already connected: skipping permissions goes to the waiting page', (tester) async {
      final rig = await pumpGate(tester, settings: const AppSettings(loaded: true, apiKey: 'sk-test'));
      await chooseThisPhone(tester);
      await tester.tap(find.widgetWithText(FilledButton, '继续'));
      await frames(tester);
      await tester.tap(find.widgetWithText(TextButton, _zh.accessSkip));
      await frames(tester);
      expect(find.byType(RuntimeSetupPage), findsOneWidget);
      expect(rig.prefs.setupStep, SetupStep.finishing);
    });
  });

  test('the remote backend and its account try the direct connection first', () {
    final container = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(MemorySecretStore())]);
    addTearDown(container.dispose);
    final relay = container.read(relayBackendProvider) as DshRemoteRelayBackend;
    expect(relay.peerConnector, flutterPeerConnector);
    expect(relay.account.peerConnector, flutterPeerConnector);
  });
}
