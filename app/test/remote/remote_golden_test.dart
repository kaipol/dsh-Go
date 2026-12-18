// Golden screenshots of the SSH host form, host-key dialog and drawer on an
// SSH host.
//
//   flutter test --update-goldens test/remote/remote_golden_test.dart

import 'package:dsh_app/remote/link_status.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/remote/ssh/ssh_link.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/remote/host_key_dialog.dart';
import 'package:dsh_app/ui/remote/ssh_host_form.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';
import 'support/fake_ssh.dart';

class _FakeHosts extends HostsController {
  _FakeHosts(this.hosts);

  final List<SshHostConfig> hosts;

  @override
  HostsState build() => HostsState(ssh: hosts, loaded: true);
}

class _FakeActive extends ActiveHostController {
  _FakeActive(this.host);

  final HostRef host;

  @override
  HostRef build() => host;
}

const _lab = SshHostConfig(
  id: 'ssh-lab',
  name: '实验室服务器',
  host: 'lab.example.com',
  port: 2222,
  user: 'root',
  auth: SshAuthMethod.privateKey,
);

const _connected = HostLinkStatus(
  HostLinkPhase.connected,
  completed: {...HostLinkStep.values},
  detail: '复用了远端已在运行的 DSH',
);

List<Override> _remote({
  List<SshHostConfig> hosts = const [sampleSsh, _lab],
  HostRef active = const HostRef.ssh('ssh-test'),
  HostLinkStatus status = _connected,
}) => [
  secretStoreProvider.overrideWithValue(MemorySecretStore()),
  networkKicksProvider.overrideWithValue(const Stream.empty()),
  hostsProvider.overrideWith(() => _FakeHosts(hosts)),
  activeHostProvider.overrideWith(() => _FakeActive(active)),
  hostLinkStatusProvider.overrideWith((ref, host) => Stream.value(host == active ? status : HostLinkStatus.idle)),
  localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
];

void main() {
  goldenBoth('ssh_form_new', () => const SshHostFormPage(), overrides: () => _remote(active: HostRef.local));

  goldenBoth(
    'ssh_form_testing',
    () => const SshHostFormPage(
      existing: sampleSsh,
      initialStatus: HostLinkStatus(
        HostLinkPhase.connecting,
        step: HostLinkStep.startDsh,
        completed: {HostLinkStep.connect, HostLinkStep.verifyHostKey},
        detail: '正在远端启动 DSH…',
      ),
    ),
    overrides: _remote,
    before: _scrollToEnd,
  );

  goldenBoth(
    'ssh_form_failed',
    () => const SshHostFormPage(
      existing: sampleSsh,
      initialStatus: HostLinkStatus(
        HostLinkPhase.failed,
        step: HostLinkStep.startDsh,
        completed: {HostLinkStep.connect, HostLinkStep.verifyHostKey},
        error: HostLinkError(
          HostLinkErrorKind.dshNotFound,
          '主机上没有 dsh，装好后重试，或在启动命令里填完整路径',
          detail: 'npm install -g @deepseek-ai/dsh\n启动命令示例：~/.nvm/versions/node/v22.0.0/bin/dsh web',
        ),
      ),
    ),
    overrides: _remote,
    before: _scrollToEnd,
  );

  goldenBoth(
    'host_key_dialog',
    () => const _DialogLauncher(),
    overrides: _remote,
    before: (tester) async {
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  );

  goldenBoth(
    'drawer_ssh',
    () => HomeShell(chatBuilder: (_) => const SizedBox.expand(), initiallyOpen: true),
    overrides: () => [
      ..._remote(),
      sessionsProvider.overrideWith(() => FakeSessions(sampleSessions().take(4).toList())),
      currentSessionProvider.overrideWith(() => FakeCurrentSession('s2')),
    ],
  );

  goldenBoth(
    'drawer_ssh_reconnecting',
    () => HomeShell(chatBuilder: (_) => const SizedBox.expand(), initiallyOpen: true),
    overrides: () => [
      ..._remote(
        status: const HostLinkStatus(
          HostLinkPhase.reconnecting,
          attempt: 2,
          error: HostLinkError(HostLinkErrorKind.unreachable, 'SSH 连接没有响应', retryable: true),
        ),
      ),
      sessionsProvider.overrideWith(() => FakeSessions(const [])),
    ],
  );
}

/// Scrolls a page to its end. SliverList over-estimates the extent of unbuilt
/// rows, so the position settles back over a few frames.
Future<void> _scrollToEnd(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    for (var f = 0; f < 12; f++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}

class _DialogLauncher extends StatelessWidget {
  const _DialogLauncher();

  @override
  Widget build(BuildContext context) {
    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmHostKey(
                context,
                HostKeyPrompt(
                  hostName: '电脑',
                  address: sampleSsh.address,
                  key: const PresentedHostKey('ssh-ed25519', 'SHA256:LT+mgCqG77AFbB1kIh6ludgYZ6hBkWPKXA64IJAicIk'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }
}
