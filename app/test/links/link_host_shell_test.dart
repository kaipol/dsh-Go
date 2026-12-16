// A link that cold-starts the app reaches its feature through the real home
// shell (LinkHost lives in its stack), with arrivals held until Dart says `ready`.

import 'package:dsh_app/links/app_links.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

const _channel = MethodChannel('dsh/links');

/// Holds arrivals until `ready`, then pushes them as `link` calls.
class _FakeLinksNative {
  _FakeLinksNative(this.tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'ready') return null;
      readyCalls++;
      _ready = true;
      final held = List.of(_held);
      _held.clear();
      Future<void>.microtask(() async {
        for (final event in held) {
          await _push(event);
        }
      });
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
  }

  final WidgetTester tester;
  final _held = <Map<String, Object?>>[];
  bool _ready = false;
  int readyCalls = 0;

  Future<void> arrive(String uri) async {
    final event = {'uri': uri};
    if (_ready) {
      await _push(event);
    } else {
      _held.add(event);
    }
  }

  Future<void> _push(Map<String, Object?> event) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    _channel.name,
    const StandardMethodCodec().encodeMethodCall(MethodCall('link', event)),
    (_) {},
  );
}

Widget _shell() => ProviderScope(
  overrides: [
    networkKicksProvider.overrideWithValue(const Stream.empty()),
    localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
    sessionsProvider.overrideWith(() => FakeSessions(const [])),
  ],
  child: MaterialApp(
    theme: buildLightTheme(),
    home: HomeShell(chatBuilder: (_) => const SizedBox.expand()),
  ),
);

void main() {
  testWidgets('a cold-start dshgo:// link reaches a handler registered during startup', (tester) async {
    final native = _FakeLinksNative(tester);
    await native.arrive('dshgo://demo/hello?payload=cold');

    await tester.pumpWidget(_shell());
    await tester.pump();
    expect(native.readyCalls, 1);

    final container = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
    final got = <Uri>[];
    await tester.pump(const Duration(seconds: 1));
    container.read(linkRouterProvider).registerLinkHandler('demo/hello', (uri) async {
      got.add(uri);
      return true;
    });
    await tester.pump();
    expect(got.single.queryParameters['payload'], 'cold');

    await native.arrive('dshgo://demo/hello?payload=warm');
    await tester.pump();
    expect(got.map((uri) => uri.queryParameters['payload']), ['cold', 'warm']);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('无法打开这个链接'), findsNothing);
  });

  testWidgets('the home shell without links leaves no timers or errors behind', (tester) async {
    await tester.pumpWidget(_shell());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
}
