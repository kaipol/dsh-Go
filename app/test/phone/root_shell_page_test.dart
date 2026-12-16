import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/phone/root_shell_channel.dart';
import 'package:dsh_app/ui/phone/root_shell_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart' show goldenApp;

const _methods = MethodChannel('dsh/phone');

class _NativeRootShell {
  final calls = <MethodCall>[];
  final policyCalls = <Map<Object?, Object?>>[];
  String mode = 'GUARDED';
  bool enabled = true;
  final safe = <String>{'ls'};
  final full = <String>{'id', 'ls'};

  Map<String, Object?> status() => {
        'v': 1,
        'supported': true,
        'enabled': enabled,
        'effective': enabled && mode != 'ORIGINAL',
        'mode': mode,
        'phoneControlEnabled': true,
        'rootAvailable': true,
        'reasonCode': null,
        'groups': [
          {'id': 'read', 'title': 'Read', 'desc': 'Read files'},
          {'id': 'packages', 'title': 'Packages', 'desc': 'Package manager'},
          {'id': 'script', 'title': 'Scripts', 'desc': 'Script execution'},
        ],
        'catalog': [
          {'id': 'id', 'name': 'id', 'program': 'id', 'group': 'read', 'description': 'Show current identity', 'safe': true, 'safeAllowed': safe.contains('id'), 'fullAllowed': full.contains('id')},
          {'id': 'ls', 'name': 'ls', 'program': 'ls', 'group': 'read', 'description': 'List files', 'safe': true, 'safeAllowed': safe.contains('ls'), 'fullAllowed': full.contains('ls')},
          {'id': 'apt', 'name': 'apt', 'program': 'apt', 'group': 'packages', 'description': 'Package manager', 'safe': false, 'safeAllowed': false, 'fullAllowed': full.contains('apt')},
          {'id': 'sh', 'name': 'sh', 'program': 'sh', 'group': 'script', 'description': 'Shell interpreter', 'safe': false, 'safeAllowed': false, 'fullAllowed': full.contains('sh')},
        ],
        'history': [
          {'id': 'history-1', 'taskId': 8, 'lifecycle': 2, 'commandId': 'ls', 'startedAt': 1000, 'finishedAt': 1100, 'exitCode': 0, 'errorCode': null, 'timedOut': false, 'cancelled': false},
        ],
        'safeCommands': safe.toList(),
        'fullCommands': full.toList(),
        'sdcardAccessEnabled': false,
      };

  Future<Object?> call(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'rootShellStatus':
        return status();
      case 'configureRootShell':
        final args = (call.arguments as Map).cast<Object?, Object?>();
        mode = args['mode'] as String;
        enabled = args['enabled'] as bool;
        return {'ok': true};
      case 'configureRootShellPolicy':
        final args = (call.arguments as Map).cast<Object?, Object?>();
        policyCalls.add(args);
        safe
          ..clear()
          ..addAll((args['safeCommands'] as List).cast<String>());
        full
          ..clear()
          ..addAll((args['fullCommands'] as List).cast<String>());
        return {'ok': true};
      case 'rootShellClearHistory':
        return true;
      case 'rootShellStop':
        return true;
      default:
        throw MissingPluginException(call.method);
    }
  }
}

Future<void> _pump(WidgetTester tester, _NativeRootShell native) async {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_methods, native.call);
  addTearDown(() => messenger.setMockMethodCallHandler(_methods, null));
  await tester.pumpWidget(goldenApp(home: const RootShellPage(), brightness: Brightness.light));
  await tester.pumpAndSettle();
}

Future<void> _openCatalog(WidgetTester tester) async {
  await tester.tap(find.text(appL10n.rootShellShowCatalog));
  await tester.pumpAndSettle();
  final expand = find.byKey(const ValueKey('root-shell-group-expand-read'));
  await tester.scrollUntilVisible(expand, 240, scrollable: find.byType(Scrollable).first);
  await tester.tap(expand);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('enabled SAFE to FULL transition asks for explicit confirmation', (tester) async {
    final native = _NativeRootShell();
    await _pump(tester, native);

    await tester.tap(find.byType(DropdownButton<RootShellMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FULL').last);
    await tester.pumpAndSettle();

    expect(find.text(appL10n.rootShellConfirmFullTitle), findsOneWidget);
    expect(find.text(appL10n.rootShellChangeConfirm), findsOneWidget);
    expect(native.calls.where((call) => call.method == 'configureRootShell'), isEmpty);

    await tester.tap(find.text(appL10n.rootShellCancel));
    await tester.pumpAndSettle();
    expect(native.calls.where((call) => call.method == 'configureRootShell'), isEmpty);
  });

  testWidgets('SAFE and FULL command choices save independently', (tester) async {
    final native = _NativeRootShell();
    await _pump(tester, native);
    await _openCatalog(tester);

    final safeId = find.byKey(const ValueKey('root-shell-safe-id'));
    final fullId = find.byKey(const ValueKey('root-shell-full-id'));
    expect(tester.widget<Switch>(safeId).value, isFalse);
    expect(tester.widget<Switch>(fullId).value, isTrue);
    await tester.tap(safeId);
    await tester.pumpAndSettle();

    expect(native.policyCalls, hasLength(1));
    expect(native.policyCalls.single['safeCommands'], contains('id'));
    expect(native.policyCalls.single['fullCommands'], contains('id'));
    expect(tester.widget<Switch>(fullId).value, isTrue);

    await tester.tap(fullId);
    await tester.pumpAndSettle();
    expect(native.policyCalls, hasLength(2));
    expect(native.policyCalls.last['safeCommands'], contains('id'));
    expect(native.policyCalls.last['fullCommands'], isNot(contains('id')));
  });

  testWidgets('recent command ID history shows the local-storage disclosure', (tester) async {
    final native = _NativeRootShell();
    await _pump(tester, native);
    await tester.scrollUntilVisible(find.text(appL10n.rootShellRecent), 240, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining(appL10n.rootShellHistorySecretWarning), findsOneWidget);
    expect(find.text('ls'), findsOneWidget);
    expect(find.textContaining(appL10n.rootShellRecentCount(1)), findsOneWidget);
  });
}
