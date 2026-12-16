import 'dart:async';

import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/onboarding_state.dart';
import 'package:dsh_app/ui/engine/local_uninstall.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Bridge extends RuntimeBridge {
  _Bridge(MethodChannel methods) : super(methods: methods);
  @override
  Stream<RuntimeEvent> get events => const Stream.empty();
  @override
  Future<RuntimeStatus> status() async => const RuntimeStatus(phase: RuntimePhase.notInstalled);
  @override
  Future<RuntimeLogSnapshot> logSnapshot({int lines = 300}) async => const RuntimeLogSnapshot([], 0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/runtime-recovery');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  final rejected = throwsA(isA<PlatformException>().having((error) => error.code, 'code', 'runtime_not_stopped'));
  late ProviderContainer container;

  ProviderContainer createContainer() {
    final c = ProviderContainer(overrides: [runtimeBridgeProvider.overrideWithValue(_Bridge(channel))]);
    c.read(localRuntimeProvider);
    c.read(onboardingPrefsProvider);
    return c;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    container = createContainer();
    await Future<void>.delayed(Duration.zero);
  });
  tearDown(() {
    container.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('reset forwards the selected data and completes on the native reply', () async {
    await container.read(localRuntimeProvider.notifier).resetKeeping(ResetKeep.suggested);
    expect(calls.single.method, 'reset');
    expect(calls.single.arguments, {
      'keep': ['uiAndSkills'],
    });
  });

  test('overlapping uninstalls share one reset and a refusal releases the slot for retry', () async {
    final firstReset = Completer<void>();
    final release = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (!firstReset.isCompleted) {
        firstReset.complete();
        await release.future;
        throw PlatformException(code: 'runtime_not_stopped');
      }
      return null;
    });
    final first = LocalUninstall.run(container);
    await firstReset.future;
    expect(LocalUninstall.run(container), same(first));
    expect(calls.single.arguments, {'keep': <String>[]});
    release.complete();
    await expectLater(first, rejected);
    final prefs = await SharedPreferences.getInstance();
    expect(container.read(onboardingPrefsProvider).localDeclined, isFalse);
    expect(prefs.getBool('onboarding_local_declined'), isFalse);

    await LocalUninstall.run(container);
    expect(calls.map((call) => call.method), ['reset', 'reset']);
    expect(container.read(onboardingPrefsProvider).localDeclined, isTrue);
    expect(prefs.getBool('onboarding_local_declined'), isTrue);
  });

  test('different containers own separate uninstall transactions', () async {
    final other = createContainer();
    await Future<void>.delayed(Duration.zero);
    final bothReset = Completer<void>();
    final release = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (calls.length == 2) bothReset.complete();
      await release.future;
      throw PlatformException(code: 'runtime_not_stopped');
    });
    final first = LocalUninstall.run(container);
    final second = LocalUninstall.run(other);
    expect(second, isNot(same(first)));
    await bothReset.future;
    release.complete();
    await Future.wait([expectLater(first, rejected), expectLater(second, rejected)]);
    other.dispose();
    await expectLater(LocalUninstall.run(other), throwsStateError);
    expect(calls.map((call) => call.method), ['reset', 'reset']);
    expect(container.read(onboardingPrefsProvider).localDeclined, isFalse);
  });

  test('synchronous preference listeners cannot reenter before the uninstall slot is registered', () async {
    Future<void>? reentered;
    final subscription = container.listen(onboardingPrefsProvider, (previous, next) {
      if (next.localDeclined) reentered ??= LocalUninstall.run(container);
    });
    final first = LocalUninstall.run(container);
    await first;
    subscription.close();
    expect(reentered, same(first));
    expect(calls.single.method, 'reset');
    expect(container.read(onboardingPrefsProvider).localDeclined, isTrue);
  });
}
