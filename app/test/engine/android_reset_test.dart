import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/engine_control.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/safe_mode_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/engine/engine_screen.dart';
import 'package:dsh_app/ui/engine/engine_status.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:dsh_app/ui/safe_mode/engine_failure_card.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../safe_mode/support.dart' show FakeBridge, failedAt;
import '../shell/golden_harness.dart';

final _zh = lookupL10n(AppLocale.zhCN);
final _en = lookupL10n(AppLocale.en);

class _Bridge extends FakeBridge {
  final resets = <ResetKeep>[];

  @override
  Future<void> reset({ResetKeep keep = const ResetKeep()}) async => resets.add(keep);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Android reports a killed engine consistently', () {
    final kill = RuntimeFailure(kind: FailureKind.killed, at: failedAt);
    final model = FailureCardModel.of(kill, lkgUseful: false);
    expect(model.title, _zh.phoneFailureKilled);
    expect(model.body, _zh.phoneFailureKilledHint);
    final status = RuntimeStatus(phase: RuntimePhase.error, failure: kill);
    expect(EngineStatusView.of(LocalRuntimeState(loaded: true, status: status)).label, _zh.phoneEngineKilled);
    expect(failureOneLiner(kill), _zh.stateSafeKilled);
  });

  test('launch waits on an Android error or a held install', () {
    final kill = RuntimeFailure(kind: FailureKind.killed, at: failedAt);
    expect(EngineControl.startsAtLaunch(RuntimeStatus(phase: RuntimePhase.error, failure: kill)), isFalse);
    expect(EngineControl.startsAtLaunch(const RuntimeStatus(phase: RuntimePhase.installed)), isTrue);
    expect(
      EngineControl.startsAtLaunch(const RuntimeStatus(phase: RuntimePhase.installed, strikes: 2, autoSafe: false)),
      isFalse,
    );
  });

  testWidgets('Android reset reaches the bridge only after confirmation and keeps the selected data', (tester) async {
    final bridge = _Bridge();
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390 * 2, 3600 * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      goldenApp(
        home: const EngineScreen(),
        brightness: Brightness.light,
        overrides: [
          operatingSystemProvider.overrideWithValue('android'),
          runtimeBridgeProvider.overrideWithValue(bridge),
          activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
          hostsProvider.overrideWith(FixedHosts.new),
          localRuntimeProvider.overrideWith(
            () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_zh.localEnvUninstallHint), findsOneWidget);
    await tester.tap(find.text(_zh.phoneEngineReset));
    await tester.pumpAndSettle();
    expect(bridge.resets, isEmpty);
    expect(find.text(_zh.phoneEngineKeepUiSkills), findsOneWidget);
    await tester.tap(find.text(_zh.phoneEngineDeleteReset));
    await tester.pumpAndSettle();
    expect(bridge.resets, [ResetKeep.suggested]);
  });

  test('search finds Android reset and uninstall, including freeing space', () {
    List<String> ids(String q) => [
      for (final hit in searchSettings(q, spots: SettingsIndex.spots, features: featureSections, zh: _zh, en: _en))
        hit.spot?.id ?? '',
    ];
    expect(ids('卸载'), contains('engine-uninstall'));
    expect(ids('重置'), contains('engine-reset'));
    expect(ids('释放空间'), contains('engine-uninstall'));
  });
}
