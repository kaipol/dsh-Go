// Routes Android shares, launcher shortcuts and opened files into the chat.
// Arrivals wait for this widget while the splash or onboarding is visible.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../links/launcher_entries.dart';
import '../../links/link_router.dart' show linkRouterProvider;
import '../../links/share_intake.dart';
import '../../state/attachments.dart';
import '../../state/compose_inbox.dart';
import '../../state/draft_store.dart';
import '../../state/hosts_state.dart';
import '../../state/phone_skill_draft_target.dart';
import '../../state/sessions_state.dart';
import '../common/discard_guard.dart';

/// Draws nothing. Put it once in the home shell's stack, next to [LinkHost].
class SystemEntryHost extends ConsumerStatefulWidget {
  const SystemEntryHost({super.key, this.onReveal});

  /// Brings the chat out from under the sessions drawer.
  final ValueChanged<bool>? onReveal;

  @override
  ConsumerState<SystemEntryHost> createState() => _SystemEntryHostState();
}

class _SystemEntryHostState extends ConsumerState<SystemEntryHost> {
  StreamSubscription<IncomingShare>? _shares;
  StreamSubscription<LauncherEntry>? _entries;
  VoidCallback? _offFiles;
  int _entryGeneration = 0;
  int _lastDraftEntry = 0;

  @override
  void initState() {
    super.initState();
    _shares = ref.read(shareIntakeProvider).shares.listen((share) => unawaited(_onShare(share)));
    _entries = ref.read(launcherBridgeProvider).entries.listen((entry) => unawaited(_onEntry(entry)));
    _offFiles = ref.read(linkRouterProvider).registerFileFallback(_onFile);
    ref.listenManual(recentShortcutsProvider, (_, recents) {
      if (recents != null) unawaited(ref.read(launcherBridgeProvider).setRecent(recents));
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    unawaited(_shares?.cancel());
    unawaited(_entries?.cancel());
    _offFiles?.call();
    super.dispose();
  }

  Future<void> _onShare(IncomingShare share) async {
    final request = await ComposeRequest.fromShare(share, heldBytes: _heldDraftBytes);
    if (mounted) await _compose(request);
  }

  int get _heldDraftBytes {
    final key = ref.read(currentSessionProvider) ?? 'new';
    final draft = ref.read(draftStoreProvider).drafts[key];
    return totalAttachmentBytes(draft?.attachments ?? const []);
  }

  Future<void> _onEntry(LauncherEntry entry) async {
    final generation = ++_entryGeneration;
    var selection = entry is OpenChatEntry && entry.draftId != null
        ? ref.read(currentSessionProvider.notifier).selectionRevision
        : null;
    if (selection != null) _lastDraftEntry = generation;
    bool current() => mounted && generation >= _lastDraftEntry &&
        (selection == null ||
            (generation == _entryGeneration && ref.read(currentSessionProvider.notifier).selectionRevision == selection));

    switch (entry) {
      case NewChatEntry(:final text):
        if (mounted) await _compose(ComposeRequest(text: text));
      case OpenChatEntry(:final host, :final sessionId, :final draftId):
        if (!await _showChat(current: current) || !current()) return;
        if (host.kind == HostKind.ssh) {
          final selected = ref.read(currentSessionProvider.notifier).selectionRevision;
          await ref.read(hostsProvider.notifier).ready;
          if (!mounted || generation != _entryGeneration) return;
          if (ref.read(currentSessionProvider.notifier).selectionRevision != selected) return;
          final hosts = ref.read(hostsProvider);
          if (hosts.sshById(host.id) == null) {
            final problem = hosts.loaded ? appL10n.shellChatGone : appL10n.commonFailedTryAgain;
            ref.read(composeInboxProvider.notifier).push(ComposeRequest(problems: [problem]));
            return;
          }
        }
        if (draftId != null && !ref.read(activeHostProvider).isLocal && ref.read(currentSessionProvider) != null) {
          final previousHost = ref.read(activeHostProvider);
          final session = ref.read(currentSessionProvider.notifier)..select(null);
          selection = session.selectionRevision;
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
          if (!current() || ModalRoute.isCurrentOf(context) == false || ref.read(activeHostProvider) != previousHost) return;
        }
        ref.read(activeHostProvider.notifier).select(host);
        ref.read(currentSessionProvider.notifier).select(sessionId);
        if (draftId != null || ref.exists(phoneSkillDraftTargetProvider)) {
          ref.read(phoneSkillDraftTargetProvider.notifier).open(sessionId, draftId);
        }
    }
  }

  Future<bool> _onFile(Uri uri) async {
    if (uri.scheme != 'file') return false;
    final request = await ComposeRequest.fromFile(uri.toFilePath(), heldBytes: _heldDraftBytes);
    if (!mounted) return false;
    await _compose(request);
    return true;
  }

  Future<void> _compose(ComposeRequest request) async {
    await _showChat();
    if (!mounted) return;
    ref.read(composeInboxProvider.notifier).push(request);
  }

  Future<bool> _showChat({bool Function()? current}) async {
    if (!mounted || !await DiscardGuard.confirmLeave(context) || !mounted || current?.call() == false) {
      return false;
    }
    widget.onReveal?.call(false);
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    return true;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
