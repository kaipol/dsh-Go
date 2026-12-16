import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/onboarding_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/engine/engine_screen.dart';
import 'package:dsh_app/ui/shell/root_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../onboarding/local_optional_support.dart';
import '../shell/golden_harness.dart';

RuntimeStatus snapshot({String phase = 'error', String? installed}) => RuntimeStatus.fromMap({
  'bundledVersion': bundled,
  'installedVersion': installed,
  'phase': phase,
  'error': 'synthetic retained native failure',
});

Future<void> frames(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> showScreen(WidgetTester tester, RecordingLocalRuntime runtime) async {
  usePhoneSurface(tester);
  await tester.pumpWidget(
    goldenApp(
      home: const RootGate(home: EngineScreen()),
      brightness: Brightness.light,
      prefs: const OnboardingPrefs(
        loaded: true,
        welcomeSeen: true,
        officialChannelsSeen: true,
        keySkipped: true,
        localDeclined: true,
      ),
      overrides: [
        operatingSystemProvider.overrideWithValue('android'),
        localRuntimeProvider.overrideWith(() => runtime),
        localRuntimeLogsProvider.overrideWithBuild((ref, notifier) => const []),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true, autoStartLocal: false))),
        footprint(roomyPhone),
      ],
    ),
  );
  await frames(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final installed in [null, bundled]) {
    testWidgets('Android error with installed version=${installed != null} offers restart', (tester) async {
      final runtime = RecordingLocalRuntime(LocalRuntimeState(loaded: true, status: snapshot(installed: installed)));
      await showScreen(tester, runtime);
      expect(find.text('安装运行环境'), findsNothing);
      expect(find.text('重新启动'), findsOneWidget);
      expect(runtime.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await frames(tester, 1);
    });
  }

  for (final phase in ['starting', 'stopping', 'installing']) {
    testWidgets('$phase without installed version does not expose install', (tester) async {
      final runtime = RecordingLocalRuntime(LocalRuntimeState(loaded: true, status: snapshot(phase: phase)));
      // RootGate owns installing navigation; exercise actual EngineActions directly for busy controls.
      usePhoneSurface(tester);
      await tester.pumpWidget(
        goldenApp(
          home: Scaffold(body: EngineActions(phase: RuntimePhase.parse(phase))),
          brightness: Brightness.light,
          overrides: [
            operatingSystemProvider.overrideWithValue('android'),
            localRuntimeProvider.overrideWith(() => runtime),
          ],
        ),
      );
      await frames(tester);
      expect(find.text('安装运行环境'), findsNothing);
      expect(runtime.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await frames(tester, 1);
    });
  }
}
