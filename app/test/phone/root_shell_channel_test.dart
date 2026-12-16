import 'package:dsh_app/phone/root_shell_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dsh/phone');

  test('status parses catalog groups, SAFE/FULL allowlists, and bounded history', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'rootShellStatus');
      return {
        'v': 1, 'supported': true, 'enabled': true, 'effective': true, 'mode': 'GUARDED',
        'phoneControlEnabled': true, 'rootAvailable': true, 'reasonCode': null,
        'groups': [{'id': 'read', 'title': '只读命令', 'desc': '状态'}],
        'catalog': [{'id': 'ls', 'name': 'ls', 'program': 'ls', 'group': 'read', 'description': '列目录', 'safe': true, 'safeAllowed': true, 'fullAllowed': false}],
        'safeCommands': ['ls'], 'fullCommands': ['id'], 'sdcardAccessEnabled': true,
        'history': [{'id': 'a', 'taskId': 4, 'lifecycle': 7, 'commandId': 'ls', 'startedAt': 1234, 'finishedAt': 1235, 'exitCode': 0}],
        'limits': {'maxTimeoutMs': 60000},
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final status = await const RootShellChannel().status();
    expect(status.supported, isTrue);
    expect(status.groups.single.id, 'read');
    expect(status.catalog.single.description, '列目录');
    expect(status.safeCommands, {'ls'});
    expect(status.fullCommands, {'id'});
    expect(status.sdcardAccessEnabled, isTrue);
    expect(status.history.single.taskId, 4);
    expect(status.history.single.exitCode, 0);
  });

  test('policy and history changes use independent native methods', () async {
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'rootShellClearHistory' ? true : {'ok': true};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect((await const RootShellChannel().configurePolicy(safeCommands: {'ls'}, fullCommands: {'cp'}, sdcardAccessEnabled: true)).ok, isTrue);
    expect(await const RootShellChannel().clearHistory(), isTrue);
    expect(calls.map((call) => call.method), ['configureRootShellPolicy', 'rootShellClearHistory']);
    expect(calls.first.arguments, {'safeCommands': ['ls'], 'fullCommands': ['cp'], 'sdcardAccessEnabled': true});
  });
}
