import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' show GatewayPairLink;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/computers_state.dart' show PairedComputer;
import '../../state/hosts_state.dart';
import '../../state/remote_pairing_state.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'host_key_dialog.dart' show activateHost;

class RemotePairingPage extends ConsumerStatefulWidget {
  const RemotePairingPage({super.key, this.link});

  /// A `dshgo://pair` link that came by itself.
  final String? link;

  static Route<void> route({String? link}) => MaterialPageRoute<void>(
    builder: (_) => RemotePairingPage(link: link),
  );

  @override
  ConsumerState<RemotePairingPage> createState() => _RemotePairingPageState();
}

class _RemotePairingPageState extends ConsumerState<RemotePairingPage> {
  bool _switchFailed = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    if (widget.link case final link?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(ref.read(remotePairingProvider.notifier).submitComputerLink(link));
      });
    }
  }

  Future<void> _finish(PairedComputer computer) async {
    if (_finishing) return;
    _finishing = true;
    setState(() => _switchFailed = false);
    final navigator = Navigator.of(context);
    var ok = false;
    try {
      ok = await activateHost(context, ref, HostRef.computer(computer.id));
    } catch (_) {
      ok = false;
    } finally {
      _finishing = false;
    }
    if (ok) {
      if (navigator.mounted) navigator.pop();
    } else if (mounted) {
      setState(() => _switchFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final flow = ref.watch(remotePairingProvider);
    ref.listen(remotePairingProvider.select((s) => s.computer), (_, computer) {
      if (computer != null) unawaited(_finish(computer));
    });
    final notifier = ref.read(remotePairingProvider.notifier);
    final Widget body = switch (flow.step) {
      PairingStep.awaitingLink => _PasteStep(onSubmit: notifier.submitComputerLink),
      PairingStep.confirming => _ConfirmStep(link: flow.link!, onConfirm: () => unawaited(notifier.confirm()), onBack: notifier.restart),
      PairingStep.pairing => _Busy(label: l10n.remotePairConnecting(flow.link?.name ?? l10n.commonRemoteHost)),
      PairingStep.done when _switchFailed => _SwitchFailed(
        hostName: flow.computer?.name ?? '',
        onRetry: () => unawaited(_finish(flow.computer!)),
      ),
      PairingStep.done => _Busy(label: l10n.remotePairConnecting(flow.computer?.name ?? '')),
      PairingStep.failed => _FailedStep(message: flow.error!, onRetry: notifier.restart),
    };
    return AppPage.list(
      title: l10n.remotePairTitle,
      subtitle: Text(l10n.computerPairSubtitle),
      children: [Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), child: body)],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => GlassSurface(
    tier: GlassTier.card,
    borderRadius: AppShape.radiusLg,
    padding: const EdgeInsets.all(18),
    child: child,
  );
}

class _Busy extends StatelessWidget {
  const _Busy({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => _Card(
    child: Row(
      children: [
        const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
        const SizedBox(width: 14),
        Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyLarge)),
      ],
    ),
  );
}

class _PasteStep extends ConsumerStatefulWidget {
  const _PasteStep({required this.onSubmit});

  final ValueChanged<String> onSubmit;

  @override
  ConsumerState<_PasteStep> createState() => _PasteStepState();
}

class _PasteStepState extends ConsumerState<_PasteStep> {
  final _link = TextEditingController();

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.l10n.remotePairPasteEmpty)));
      return;
    }
    setState(() => _link.text = text);
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final link = _link.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(AppIcons.computer, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairInputHint, style: Theme.of(context).textTheme.bodyMedium)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _link,
                minLines: 1,
                maxLines: 3,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(border: const OutlineInputBorder(), hintText: l10n.remotePairInputLabel),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => unawaited(_paste()),
                icon: const Icon(AppIcons.paste, size: 18),
                label: Text(l10n.remotePairPasteLink),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: link.isEmpty ? null : () => widget.onSubmit(link),
                child: Text(l10n.remotePairSubmit),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConfirmStep extends StatelessWidget {
  const _ConfirmStep({required this.link, required this.onConfirm, required this.onBack});

  final GatewayPairLink link;
  final VoidCallback onConfirm;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.remotePairConfirmTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 14),
              Text('${l10n.remotePairComputer}: ${link.name.isEmpty ? l10n.computerThisComputer : link.name}'),
              const SizedBox(height: 8),
              Text(l10n.computerPairAddress, style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary)),
              const SizedBox(height: 4),
              SelectableText(link.addresses.isEmpty ? l10n.commonNotSet : link.addresses.join('\n')),
              const SizedBox(height: 12),
              Text(l10n.computerPairHint, style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(onPressed: onConfirm, child: Text(l10n.remotePairConfirm)),
        TextButton(onPressed: onBack, child: Text(l10n.remotePairNotThis)),
      ],
    );
  }
}

class _FailedStep extends StatelessWidget {
  const _FailedStep({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.l10n.remotePairFailedTitle, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(message),
        const SizedBox(height: 12),
        FilledButton(onPressed: onRetry, child: Text(context.l10n.remotePairPasteAgain)),
      ],
    ),
  );
}

class _SwitchFailed extends StatelessWidget {
  const _SwitchFailed({required this.hostName, required this.onRetry});

  final String hostName;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.l10n.remotePairSwitchFailedTitle(hostName), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(context.l10n.remotePairSwitchFailedBody),
        const SizedBox(height: 12),
        FilledButton(onPressed: onRetry, child: Text(context.l10n.commonRetry)),
      ],
    ),
  );
}
