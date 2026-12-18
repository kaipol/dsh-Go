// Goldens of the settings family's secondary pages that have no other home:
// diagnostics and background running.
//
//   flutter test --update-goldens test/settings

import 'dart:async';

import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/settings/background_guide_page.dart';
import 'package:dsh_app/ui/settings/diagnostics_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

class _SilentRuntimeBridge extends RuntimeBridge {
  @override
  Stream<RuntimeEvent> get events => const Stream.empty();
}

void main() {

  goldenBoth(
    'diagnostics',
    () => const DiagnosticsPage(),
    overrides: () => [
      localRuntimeProvider.overrideWith(
        () => FakeRuntime(const LocalRuntimeState(loaded: true, status: _runningCompatible)),
      ),
      localRuntimeLogsProvider.overrideWithBuild((ref, notifier) => sampleLogs),
      settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
    ],
  );

  goldenBoth(
    'background_guide',
    () => const BackgroundGuidePage(),
    overrides: () => [
      runtimeBridgeProvider.overrideWithValue(_SilentRuntimeBridge()),
      backgroundProtectionProvider.overrideWith((ref) async => null),
      batteryExemptProvider.overrideWith((ref) async => false),
    ],
    before: (tester) async {
      await tester.tap(find.text('小米 / Redmi（HyperOS、MIUI）'));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );
}

/// [runningStatus] as the native side reports a running engine: the process
/// it observes, launched compatibly.
const _runningCompatible = RuntimeStatus(
  phase: RuntimePhase.running,
  abi: 'arm64-v8a',
  bundledVersion: 'r1-dsh0.2.0-rc.2-node24.22.1-ubuntu24.04.5-a45b1e8964a3',
  installedVersion: 'r1-dsh0.2.0-rc.2-node24.22.1-ubuntu24.04.5-a45b1e8964a3',
  dshVersion: '0.2.0-rc.2',
  nodeVersion: '24.22.1',
  baseUrl: 'http://127.0.0.1:3080',
  token: 'golden-token',
  currentExecutionMode: 'proot',
  launchSelectedMode: 'proot',
  launchSpawned: true,
);
