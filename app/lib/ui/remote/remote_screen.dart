import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/local_footprint.dart';
import '../../runtime/runtime_state.dart';
import '../../state/computers_state.dart';
import '../../state/connection_state.dart';
import '../../state/hosts_state.dart';
import '../common/app_dialog.dart';
import '../common/overview_card.dart';
import '../common/status_chip.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'host_key_dialog.dart' show activateHost;
import 'host_status.dart';
import 'link_progress.dart' show LinkErrorBox;
import 'pairing_page.dart';
import 'ssh_host_form.dart';

/// 远程主机: SSH hosts and computers paired directly with DSH Go. DSH Remote
/// account/relay connections are not part of this Android build.
class RemoteScreen extends ConsumerStatefulWidget {
  const RemoteScreen({super.key});

  @override
  ConsumerState<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends ConsumerState<RemoteScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(hostsProvider.notifier).ready);
    });
  }

  Future<void> _use(HostRef host) async {
    final navigator = Navigator.of(context);
    if (ref.read(activeHostProvider) == host) {
      final failed = ref.read(hostLinkStatusProvider(host)).value?.phase == HostLinkPhase.failed;
      if (!failed) {
        navigator.maybePop();
        return;
      }
      if (await activateHost(context, ref, host)) ref.read(remoteConnectionProvider(host).notifier).retry();
      return;
    }
    final ok = await activateHost(context, ref, host);
    if (ok && navigator.mounted) navigator.maybePop();
  }

  Future<void> _addSsh() async {
    final saved = await Navigator.of(context)
        .push<SshHostConfig>(MaterialPageRoute(builder: (_) => const SshHostFormPage()));
    if (saved == null || !mounted) return;
    final nothingHere = ref.read(localRuntimeProvider).status.runtimeMissing;
    if (nothingHere && ref.read(activeHostProvider).isLocal) await _use(HostRef.ssh(saved.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ssh = ref.watch(hostsProvider.select((s) => s.ssh));
    final readFailed = ref.watch(hostsProvider.select((s) => s.readError != null));
    final active = ref.watch(activeHostProvider);
    final hostCount = ssh.length + ref.watch(computersProvider.select((s) => s.computers.length));
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    return AppPage.list(
      title: l10n.commonRemoteHost,
      subtitle: Text(l10n.remoteHostsIntro),
      children: [
        _ActiveCard(active: active),
        const _ComputersSection(),
        SettingsSection(
          title: l10n.remoteSshHosts,
          footer: Text(l10n.remoteSshRequirements),
          children: [
            if (readFailed)
              SettingsTile(
                key: const ValueKey('retry-ssh-host-list'),
                icon: AppIcons.refresh,
                title: l10n.commonRetry,
                subtitle: l10n.commonFailedTryAgain,
                onTap: () => unawaited(ref.read(hostsProvider.notifier).ready),
              ),
            for (final h in ssh)
              _SshRow(
                config: h,
                active: active == HostRef.ssh(h.id),
                onTap: () => unawaited(_use(HostRef.ssh(h.id))),
                onEdit: () => push(SshHostFormPage(existing: h)),
              ),
            SettingsTile(
              icon: AppIcons.add,
              tinted: false,
              spot: Spots.addSshHost,
              subtitle: ssh.isEmpty ? l10n.remoteSshDirect : null,
              onTap: () => unawaited(_addSsh()),
            ),
          ],
        ),
        if (hostCount > 0)
          SettingsSection(
            title: l10n.remoteConnectionSettings,
            children: [
              SettingsSwitchTile(
                key: const ValueKey('remote-auto-connect'),
                spot: Spots.remoteAutoConnect,
                subtitle: l10n.remoteAutoConnectOnStartupHint,
                value: ref.watch(remoteAutoConnectProvider),
                onChanged: (value) => unawaited(ref.read(remoteAutoConnectProvider.notifier).set(value)),
              ),
            ],
          ),
      ],
    );
  }
}

/// What the chat is talking to right now, with live state and the way back to 本机.
class _ActiveCard extends ConsumerWidget {
  const _ActiveCard({required this.active});

  final HostRef active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (active.isLocal) return const SizedBox.shrink();
    final status = ref.watch(hostLinkStatusProvider(active)).value ?? HostLinkStatus.idle;
    final view = HostStatusView.ofLink(status);
    final name = ref.watch(hostNameProvider(active)) ?? l10n.commonRemoteHost;
    final ssh = active.kind == HostKind.ssh ? ref.watch(hostsProvider).sshById(active.id) : null;
    final error = status.error;
    final needsSettings = ssh != null && error != null && !error.retryable;
    void reconnect() => ref.read(remoteConnectionProvider(active).notifier).retry();
    final failed = status.phase == HostLinkPhase.failed && error != null;
    // No runtime on this phone: 本机 is nowhere to go back to.
    final canGoLocal = ref.watch(localRuntimeProvider.select((s) => !s.status.runtimeMissing));
    return OverviewCard(
      leading: OverviewGlyph(hostKindIcon(active.kind), tint: hostKindTint(active.kind)),
      title: Text(l10n.remoteActiveHost(name)),
      subtitle: Row(
        children: [
          AnimatedStatusDot(tone: view.tone, size: 7),
          const SizedBox(width: 6),
          Flexible(child: Text(_statusLine(status, view, ssh?.address), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
      trailing: canGoLocal
          ? _EdgeTextButton(
              label: l10n.remoteSwitchToPhone,
              onPressed: () => ref.read(activeHostProvider.notifier).select(HostRef.local),
            )
          : null,
      footer: failed
          ? Padding(
              padding: const EdgeInsets.only(left: OverviewCard.inset, right: OverviewCard.inset - 12),
              child: LinkErrorBox(
                error: error,
                action: needsSettings
                    ? (
                        l10n.remoteHostSettings,
                        () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => SshHostFormPage(existing: ssh))),
                      )
                    : (l10n.commonRetry, reconnect),
              ),
            )
          : null,
    );
  }

  static String _statusLine(HostLinkStatus status, HostStatusView view, String? address) {
    if (status.phase == HostLinkPhase.reconnecting) {
      final why = status.error?.message;
      return why == null ? appL10n.remoteReconnectingEllipsis : appL10n.remoteReconnectReason(why);
    }
    if (status.phase == HostLinkPhase.connected) {
      if (address != null) return appL10n.remoteConnectedSsh(address);
      final path = status.network?.path ?? status.path;
      return path == null ? appL10n.remoteConnectedEncrypted : appL10n.remoteConnectedVia(path.label);
    }
    return view.label;
  }
}

/// Dot + word on the right of a host row.
class _HostState extends StatelessWidget {
  const _HostState(this.view);

  final HostStatusView view;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedStatusDot(tone: view.tone, size: 7),
        const SizedBox(width: 6),
        Text(view.label),
      ],
    );
  }
}

/// A trailing text button whose label ends exactly at the row's 16dp edge.
class _EdgeTextButton extends StatelessWidget {
  const _EdgeTextButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  /// Horizontal padding inside the button.
  static const _pad = 8.0;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      // Row padding (12) + button padding (8) − nudge (4) = 16 to the label.
      offset: const Offset(SettingsMetrics.trailingPad + _pad - SettingsMetrics.inset, 0),
      child: TextButton(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: _pad),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

/// A trailing 20dp icon button whose glyph ends at the row's 16dp edge.
class _EdgeIconButton extends StatelessWidget {
  const _EdgeIconButton({required this.icon, required this.tooltip, required this.onPressed});

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // Compact box 40, glyph 20: 10 of air; row padding 12 → nudge 6.
    return Transform.translate(
      offset: const Offset(SettingsMetrics.trailingPad + 10 - SettingsMetrics.inset, 0),
      child: IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        color: DshColors.of(context).textTertiary,
        icon: icon,
        onPressed: onPressed,
      ),
    );
  }
}

/// Computers paired by their DSH Go code (no account, no SSH).
class _ComputersSection extends ConsumerWidget {
  const _ComputersSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final computers = ref.watch(computersProvider.select((s) => s.computers));
    final active = ref.watch(activeHostProvider);
    return SettingsSection(
      title: l10n.computerSectionTitle,
      footer: Text(l10n.computerSectionFooter),
      children: [
        for (final computer in computers)
          Builder(
            builder: (context) {
              final host = HostRef.computer(computer.id);
              final view = active == host ? watchHostStatus(ref, host) : null;
              return SettingsTile(
                key: ValueKey('computer-${computer.id}'),
                icon: hostKindIcon(HostKind.computer),
                tinted: false,
                title: computer.name,
                subtitle: computer.addresses.firstOrNull,
                onTap: () async {
                  final navigator = Navigator.of(context);
                  if (await activateHost(context, ref, host) && navigator.mounted) unawaited(navigator.maybePop());
                },
                value: view == null ? null : _HostState(view),
                trailing: _EdgeIconButton(
                  icon: const Icon(AppIcons.configure, size: 20),
                  tooltip: l10n.commonEdit,
                  onPressed: () => unawaited(_editComputer(context, ref, computer)),
                ),
              );
            },
          ),
        SettingsTile(
          icon: AppIcons.link,
          tinted: false,
          spot: Spots.pairComputer,
          title: l10n.computerPairEntry,
          onTap: () => Navigator.of(context).push(RemotePairingPage.route()),
        ),
      ],
    );
  }
}

/// Renames a paired computer, or removes it.
Future<void> _editComputer(BuildContext context, WidgetRef ref, PairedComputer computer) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showAppDialog<(String, String)>(
    context: context,
    builder: (_) => _EditComputerDialog(initialName: computer.name),
  );
  if (result == null || !context.mounted) return;
  final computers = ref.read(computersProvider.notifier);
  final (action, nextName) = result;
  if (action == 'save') {
    try {
      await computers.rename(computer.id, nextName);
    } on Object {
      if (context.mounted) {
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.commonSaveFailedRetry)));
      }
    }
  } else if (action == 'remove') {
    final sure = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.computerRemoveTitle(computer.name)),
        content: Text(l10n.computerRemoveBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(l10n.commonCancel)),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(l10n.computerRemove)),
        ],
      ),
    );
    if (sure == true) {
      try {
        await computers.remove(computer.id);
      } on Object {
        if (context.mounted) {
          messenger
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(l10n.commonFailedTryAgain)));
        }
      }
    }
  }
}

class _EditComputerDialog extends StatefulWidget {
  const _EditComputerDialog({required this.initialName});

  final String initialName;

  @override
  State<_EditComputerDialog> createState() => _EditComputerDialogState();
}

class _EditComputerDialogState extends State<_EditComputerDialog> {
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.initialName),
      content: TextField(
        controller: _name,
        decoration: InputDecoration(labelText: l10n.computerRename),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, ('remove', '')), child: Text(l10n.computerRemove)),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.commonCancel)),
        FilledButton(onPressed: () => Navigator.pop(context, ('save', _name.text)), child: Text(l10n.commonSave)),
      ],
    );
  }
}

class _SshRow extends ConsumerWidget {
  const _SshRow({required this.config, required this.active, required this.onTap, required this.onEdit});

  final SshHostConfig config;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final view = active ? watchHostStatus(ref, HostRef.ssh(config.id)) : null;
    return Semantics(
      selected: active,
      inMutuallyExclusiveGroup: true,
      child: SettingsTile(
        icon: hostKindIcon(HostKind.ssh),
        tinted: false,
        title: config.name,
        subtitle: config.address,
        onTap: onTap,
        value: view == null ? null : _HostState(view),
        trailing: _EdgeIconButton(
          icon: const Icon(AppIcons.configure, size: 20),
          tooltip: l10n.commonEdit,
          onPressed: onEdit,
        ),
      ),
    );
  }
}
