// Pairing starts with a code or link copied from the computer. The person
// confirms the computer, enters the 8-digit code there, then the phone connects.
//
// The pairing code is shown only here: never logged, notified, copied or
// shared, and the phone never confirms for the computer.

import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' show formatPairingFingerprint;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../remote/relay/relay_backend.dart';
import '../../state/account_state.dart';
import '../../state/computers_state.dart' show PairedComputer;
import '../../state/hosts_state.dart';
import '../../state/remote_pairing_state.dart';
import '../account/account_widgets.dart' show AccountTile;
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'host_key_dialog.dart' show activateHost;

/// Whether the current Remote Server supports pairing (the entry shows only
/// then).
final relayPairingSupportProvider = FutureProvider.autoDispose<bool>((ref) async {
  final backend = ref.watch(relayBackendProvider);
  if (!backend.available || backend is! RelayPairingBackend) return false;
  return (backend as RelayPairingBackend).supportsPairing();
});

class RemotePairingPage extends ConsumerStatefulWidget {
  const RemotePairingPage({super.key, this.computers = false, this.link});

  /// Pairs a computer running DSH Go (its `dshgo://pair` code), which needs no account; else the page is
  /// for DSH Remote's codes.
  final bool computers;

  /// A `dshgo://pair` link that came by itself: shown for confirming at once.
  final String? link;

  static Route<void> route({bool computers = false, String? link}) => MaterialPageRoute<void>(
    builder: (_) => RemotePairingPage(computers: computers || link != null, link: link),
  );

  @override
  ConsumerState<RemotePairingPage> createState() => _RemotePairingPageState();
}

class _RemotePairingPageState extends ConsumerState<RemotePairingPage> {
  late final AppLifecycleListener _lifecycle;
  bool _finishing = false;

  /// Paired, but switching to the computer failed: offer to try again.
  bool _switchFailed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => ref.read(remotePairingProvider.notifier).setPaused(true),
      onShow: () => ref.read(remotePairingProvider.notifier).setPaused(false),
    );
    if (widget.link case final link?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(ref.read(remotePairingProvider.notifier).submitComputerLink(link));
      });
    }
  }

  /// Paired with a computer: connect to it.
  Future<void> _finishComputer(PairedComputer computer) async {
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
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Paired: refresh the account (this phone is signed in now) and connect.
  Future<void> _finish(RelayHost host) async {
    if (_finishing) return;
    _finishing = true;
    setState(() => _switchFailed = false);
    final navigator = Navigator.of(context);
    var ok = false;
    try {
      ref.invalidate(relayAccountProvider);
      try {
        await ref.read(relayAccountProvider.future);
      } catch (_) {}
      if (!mounted) return;
      ok = await activateHost(context, ref, HostRef.relay(host.id, name: host.name));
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
    final account = ref.watch(accountProvider);
    ref.listen(remotePairingProvider.select((s) => s.host), (_, host) {
      if (host != null) unawaited(_finish(host));
    });
    ref.listen(remotePairingProvider.select((s) => s.computer), (_, computer) {
      if (computer != null) unawaited(_finishComputer(computer));
    });
    final notifier = ref.read(remotePairingProvider.notifier);
    // A shown code stays even if the account state flickers. A computer's code needs no account.
    final gated = !account.signedIn && flow.step.index < PairingStep.claiming.index && !widget.computers;
    final Widget body = gated
        ? const _DeepSeekGate()
        : switch (flow.step) {
            PairingStep.awaitingLink => _PasteStep(
              onCode: widget.computers ? notifier.submitComputerLink : notifier.submitCode,
            ),
            PairingStep.resolving => _Busy(label: l10n.remotePairReading),
            PairingStep.confirming => _ConfirmStep(offer: flow.offer!, computer: flow.link != null),
            PairingStep.claiming => _Busy(label: l10n.remotePairClaiming),
            PairingStep.showingCode => _CodeStep(flow: flow),
            PairingStep.done when _switchFailed => _SwitchFailed(
              hostName: flow.computer?.name ?? flow.host?.name ?? '',
              onRetry: () => unawaited(flow.computer != null ? _finishComputer(flow.computer!) : _finish(flow.host!)),
            ),
            PairingStep.done => _Busy(label: l10n.remotePairConnecting(flow.computer?.name ?? flow.host?.name ?? '')),
            PairingStep.failed => _FailedStep(error: flow.error!),
          };
    return AppPage.list(
      title: l10n.remotePairTitle,
      subtitle: Text(widget.computers ? l10n.computerPairSubtitle : l10n.remotePairSubtitle),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: body),
        ),
      ],
    );
  }
}

// ── Pieces ──────────────────────────────────────────────────────────────────

String _fingerprintLines(String fingerprint) {
  final groups = formatPairingFingerprint(fingerprint).split(' ');
  return [for (var i = 0; i < groups.length; i += 4) groups.skip(i).take(4).join(' ')].join('\n');
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.fromLTRB(18, 18, 18, 18)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassSurface(
    tier: GlassTier.card,
    borderRadius: AppShape.radiusLg,
    child: Padding(padding: padding, child: child),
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

/// Pairing uses the DeepSeek account signed in on this phone: ask for it
/// first. Only its account id goes along, never a password or token.
class _DeepSeekGate extends ConsumerWidget {
  const _DeepSeekGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.remotePairNeedsDeepSeek, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                l10n.remotePairNeedsDeepSeekBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassSurface(
          tier: GlassTier.card,
          borderRadius: AppShape.radiusLg,
          child: Material(
            type: MaterialType.transparency,
            clipBehavior: Clip.antiAlias,
            shape: const RoundedSuperellipseBorder(borderRadius: AppShape.radiusLg),
            child: const AccountTile(),
          ),
        ),
      ],
    );
  }
}

class _PasteStep extends ConsumerStatefulWidget {
  const _PasteStep({required this.onCode});

  final ValueChanged<String> onCode;

  @override
  ConsumerState<_PasteStep> createState() => _PasteStepState();
}

class _PasteStepState extends ConsumerState<_PasteStep> {
  final _code = TextEditingController();

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.l10n.remotePairPasteEmpty)));
      return;
    }
    setState(() => _code.text = text);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final code = _code.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.computer, size: 22, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairInputHint, style: theme.textTheme.bodyMedium)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _code,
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
                onPressed: code.isEmpty ? null : () => widget.onCode(code),
                child: Text(l10n.remotePairSubmit),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// "Is this your computer?" — the Server, the computer's name and the full
/// fingerprint the computer's Remote plugin shows.
class _ConfirmStep extends ConsumerWidget {
  const _ConfirmStep({required this.offer, this.computer = false});

  final RelayPairingOffer offer;

  /// A computer's own code: its addresses, no Server and no fingerprint to compare.
  final bool computer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final notifier = ref.read(remotePairingProvider.notifier);
    final deepseekUserId = ref.watch(accountProvider.select((a) => a.profile?.id));
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: colors.textTertiary)),
          ),
          Expanded(
            child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.computer, size: 22, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairConfirmTitle, style: theme.textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 14),
              fact(l10n.remotePairComputer, offer.hostName.isEmpty ? l10n.remoteHostFallback : offer.hostName),
              fact(computer ? l10n.computerPairAddress : l10n.remotePairServer, offer.server),
              const SizedBox(height: 2),
              if (!computer) ...[
                Text(
                  l10n.remotePairFingerprint,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.textTertiary),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: ShapeDecoration(
                    color: colors.codeWellBg,
                    shape: Squircle.border(AppShape.md, side: BorderSide(color: colors.codeWellBorder, width: 0.5)),
                  ),
                  child: Text(
                    // Four groups a line: the same rows the computer shows, read one by one.
                    _fingerprintLines(offer.fingerprint),
                    style: AppType.mono(size: 13, color: colors.codeWellFg, height: 1.6),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                computer ? l10n.computerPairHint : l10n.remotePairFingerprintHint,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => unawaited(notifier.confirm(deepseekUserId: deepseekUserId)),
          child: Text(l10n.remotePairConfirm),
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: notifier.restart, child: Text(l10n.remotePairNotThis)),
      ],
    );
  }
}

/// The code, digit by digit, until the computer submitted it.
class _CodeStep extends ConsumerStatefulWidget {
  const _CodeStep({required this.flow});

  final PairingFlowState flow;

  @override
  ConsumerState<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends ConsumerState<_CodeStep> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final session = widget.flow.session!;
    final left = session.codeExpiresAt.difference(DateTime.now());
    final expired = left.isNegative && !widget.flow.approved;
    final seconds = left.isNegative ? 0 : left.inSeconds;
    final countdown = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final digits = session.code.split('');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
          child: Column(
            children: [
              Text(l10n.remotePairCodeTitle, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Semantics(
                label: l10n.remotePairCodeSemantics(digits.join(' ')),
                excludeSemantics: true,
                child: Row(
                  children: [
                    for (final (i, d) in digits.indexed) ...[
                      if (i == 4) const SizedBox(width: 10) else if (i > 0) const SizedBox(width: 5),
                      Expanded(child: _Digit(d)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.remotePairCodeHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.remotePairOneAttempt,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.warning, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!expired) ...[
              const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                widget.flow.approved
                    ? l10n.remotePairApproved
                    : expired
                    ? l10n.remotePairCodeExpired
                    : l10n.remotePairWaiting(countdown),
                style: theme.textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!widget.flow.approved)
          TextButton(
            onPressed: () => unawaited(ref.read(remotePairingProvider.notifier).cancel()),
            child: Text(l10n.commonCancel),
          ),
      ],
    );
  }
}

class _Digit extends StatelessWidget {
  const _Digit(this.digit);

  final String digit;

  @override
  Widget build(BuildContext context) {
    final colors = DshColors.of(context);
    return AspectRatio(
      aspectRatio: 0.78,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.codeWellBg,
          shape: Squircle.border(AppShape.md, side: BorderSide(color: colors.codeWellBorder, width: 0.5)),
        ),
        child: Center(
          child: FittedBox(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                digit,
                style: AppType.mono(size: 28, weight: FontWeight.w600, color: colors.codeWellFg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paired (this phone is signed in, the key pinned), but switching to the
/// computer did not happen: try again, or leave and pick it from the list.
class _SwitchFailed extends StatelessWidget {
  const _SwitchFailed({required this.hostName, required this.onRetry});

  final String hostName;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.remotePairSwitchFailedTitle(hostName), style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                l10n.remotePairSwitchFailedBody,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: onRetry, child: Text(l10n.commonRetry)),
        const SizedBox(height: 4),
        TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(l10n.remotePairDone)),
      ],
    );
  }
}

class _FailedStep extends ConsumerWidget {
  const _FailedStep({required this.error});

  final RelayPairingError error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final notifier = ref.read(remotePairingProvider.notifier);
    final otherServer = error.kind == RelayPairingErrorKind.otherServer && error.server != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.warning, size: 20, color: colors.danger),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairFailedTitle, style: theme.textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                otherServer ? l10n.remotePairOtherServerBody(error.server!) : error.message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (otherServer) ...[
          FilledButton(
            onPressed: () => unawaited(notifier.switchServerAndRetry()),
            child: Text(l10n.remotePairSwitchServer),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: notifier.restart, child: Text(l10n.remotePairPasteAgain)),
        ] else
          FilledButton(onPressed: notifier.restart, child: Text(l10n.remotePairPasteAgain)),
      ],
    );
  }
}
