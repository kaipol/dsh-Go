import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/plugins_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_plugin_host.dart';

void main() {
  const request = PluginInstallRequest(name: 'novel-writer', spec: 'novel-writer@2.0.0');
  late FakePluginCarrier carrier;
  late DshClient client;

  setUp(() {
    carrier = FakePluginCarrier();
    client = DshClient.withCarrier(carrier);
    carrier.handlers['pluginManager/listBundles'] = (_) => [bundleJson(request.name)];
    carrier.handlers['pluginManager/installBundle'] = (_) => throw const DshTransportException('fixture response lost');
    carrier.handlers['pluginManager/waitForInstall'] = (_) => null;
  });
  tearDown(() => client.close());

  Future<PluginInstallJob> install({HostKind kind = HostKind.local, PluginInstallRequest target = request}) {
    final container = ProviderContainer(overrides: pluginOverrides(fakeHost(client, kind: kind)));
    addTearDown(container.dispose);
    return container.read(pluginInstallsProvider.notifier).install(target);
  }

  for (final kind in [HostKind.local, HostKind.ssh]) {
    test('$kind recovers a registry install from inventory when the host has no result', () async {
      final job = await install(kind: kind);
      expect(job.phase, PluginInstallPhase.succeeded);
      expect(job.result!.application, PluginApplication.applied);
      expect(carrier.argsOf('pluginManager/waitForInstall').single['requestId'], job.requestId);
    });
  }

  test('a staged archive requires the original result even if the package appears in inventory', () async {
    carrier.handlers['pluginManager/listBundles'] = (_) => [
      if (carrier.argsOf('pluginManager/installBundle').isNotEmpty) bundleJson(request.name),
    ];
    final job = await install(
      target: const PluginInstallRequest(name: 'novel-writer', spec: '/local/package.tgz', localArchive: true),
    );
    expect(job.phase, PluginInstallPhase.failed);
    expect(job.failure!.kind, PluginFailureKind.resultUnknown);
    expect(job.result, isNull);
    expect(carrier.argsOf('pluginManager/waitForInstall').single['requestId'], job.requestId);
  });

  test('the recovered host result keeps restart and package details', () async {
    carrier.handlers['pluginManager/waitForInstall'] = (_) => {
      'stage': 'enable',
      'target': request.name,
      'bundle': request.name,
      'version': '2.0.0',
      'changed': true,
      'application': 'restart-required',
      'restartReason': 'package-moved',
      'packageResult': {'exitCode': 0, 'output': 'authoritative install result'},
    };
    final job = await install();
    expect(job.phase, PluginInstallPhase.succeeded);
    expect(job.result!.application, PluginApplication.restartRequired);
    expect(job.result!.restartReason, 'package-moved');
    expect(job.result!.changed, isTrue);
    expect(job.result!.version, '2.0.0');
    expect(job.result!.packageResult!.output, 'authoritative install result');
  });

  test('a recovered failure takes precedence over inventory', () async {
    carrier.handlers['pluginManager/waitForInstall'] = (_) =>
        installResult(application: 'failed', error: {'code': 'already-installed'});
    final job = await install();
    expect(job.phase, PluginInstallPhase.failed);
    expect(job.result!.error!.code, 'already-installed');
    expect(job.failure!.kind, PluginFailureKind.alreadyInstalled);
  });
}
