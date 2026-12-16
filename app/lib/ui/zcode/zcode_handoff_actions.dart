import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/chat_state.dart';
import '../../state/compose_inbox.dart';
import '../../state/composer_insert.dart';
import '../../state/hosts_state.dart';
import '../../state/sessions_state.dart';
import '../../state/ui_mode_state.dart';
import '../../state/web_target.dart';
import '../common/app_dialog.dart';
import '../common/brief_notice.dart';
import '../common/discard_guard.dart';
import '../theme/app_icons.dart';
import 'zcode_handoff.dart';

enum _Destination { editor, clipboard, currentChat, newChat }

typedef _Draft = ({_Destination target, String text});

class ZCodeHandoffActions extends ConsumerWidget {
  const ZCodeHandoffActions({super.key, required this.page, required this.readSelection, required this.insertDraft});

  // A navigation invalidates the pending preview, even when reloading the same URL.
  final Object Function() page;
  final Future<String> Function() readSelection;
  final Future<bool> Function(String text) insertDraft;

  Future<void> _open(BuildContext context, WidgetRef ref, {required bool toDesktop}) async {
    final l = context.l10n;
    final document = page();
    final host = ref.read(activeHostProvider);
    final session = ref.read(currentSessionProvider);
    final revision = ref.read(currentSessionProvider.notifier).selectionRevision;
    final web = ref.read(uiModeProvider).web;
    bool current() =>
        identical(document, page()) &&
        ref.read(activeHostProvider) == host &&
        ref.read(currentSessionProvider) == session &&
        ref.read(currentSessionProvider.notifier).selectionRevision == revision &&
        ref.read(uiModeProvider).web == web;
    String text = '';
    if (toDesktop) {
      if (session != null) {
        text = latestDshTurn(
          ref.read(chatProvider(session)).items,
          user: l.zcodeHandoffUser,
          assistant: l.zcodeHandoffReply,
        );
      }
    } else {
      try {
        text = await readSelection();
      } on Exception {
        // Some web editors expose only their own Copy action. Manual paste is still available.
      }
    }
    if (!context.mounted || !current()) return;
    final draft = await showAppDialog<_Draft>(
      context: context,
      builder: (_) => _Preview(initial: text, toDesktop: toDesktop, canResume: session != null && !web),
    );
    if (!context.mounted || draft == null) return;
    if (draft.target == _Destination.currentChat || draft.target == _Destination.newChat) {
      if (!await DiscardGuard.confirmLeave(context) || !context.mounted) return;
    }
    if (!current()) {
      showBriefNotice(context, l.zcodeHandoffChanged);
      return;
    }
    switch (draft.target) {
      case _Destination.editor:
        var inserted = false;
        try {
          inserted = await insertDraft(draft.text);
        } on Exception {
          // The renderer may have been replaced after the dialog closed.
        }
        if (context.mounted) showBriefNotice(context, inserted ? l.zcodeHandoffInserted : l.zcodeHandoffFocus);
      case _Destination.clipboard:
        try {
          await Clipboard.setData(ClipboardData(text: draft.text));
          if (context.mounted) showBriefNotice(context, l.zcodeHandoffCopied);
        } on PlatformException {
          if (context.mounted) showBriefNotice(context, l.commonFailed);
        }
      case _Destination.currentChat:
      case _Destination.newChat:
        final text = '${l.zcodeHandoffSource}\n${draft.text}';
        if (web) {
          ref
              .read(webOpenProvider.notifier)
              .request(const DshWebTarget(newSession: true), compose: ComposeRequest(text: text));
        } else if (draft.target == _Destination.currentChat) {
          ref.read(composerInsertProvider.notifier).request(ComposerInsert(token: text, sessionId: session));
        } else {
          ref.read(composeInboxProvider.notifier).push(ComposeRequest(text: text));
        }
        Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: context.l10n.zcodeHandoffToDesktop,
        icon: const Icon(AppIcons.computer),
        onPressed: () => _open(context, ref, toDesktop: true),
      ),
      IconButton(
        tooltip: context.l10n.zcodeHandoffToPhone,
        icon: const Icon(AppIcons.thisPhone),
        onPressed: () => _open(context, ref, toDesktop: false),
      ),
    ],
  );
}

class _Preview extends StatefulWidget {
  const _Preview({required this.initial, required this.toDesktop, required this.canResume});
  final String initial;
  final bool toDesktop;
  final bool canResume;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late final _text = TextEditingController(text: handoffText(widget.initial));
  bool _redacted = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    VoidCallback? submit(_Destination target) => _text.text.trim().isEmpty
        ? null
        : () {
            final clean = handoffText(_text.text);
            if (clean != _text.text.trim()) {
              _text.text = clean;
              setState(() => _redacted = true);
              return;
            }
            Navigator.pop<_Draft>(context, (target: target, text: clean));
          };
    return AlertDialog(
      scrollable: true,
      title: Text(widget.toDesktop ? l.zcodeHandoffToDesktop : l.zcodeHandoffToPhone),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.toDesktop ? l.zcodeHandoffDesktopHelp : l.zcodeHandoffPhoneHelp),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: 3,
              maxLines: 8,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(border: const OutlineInputBorder(), hintText: l.zcodeHandoffHint),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              _redacted ? l.zcodeHandoffFiltered : l.zcodeHandoffReview,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        if (widget.toDesktop) ...[
          TextButton(onPressed: submit(_Destination.clipboard), child: Text(l.commonCopy)),
          FilledButton(onPressed: submit(_Destination.editor), child: Text(l.zcodeHandoffInsert)),
        ] else ...[
          TextButton(onPressed: submit(_Destination.newChat), child: Text(l.commonNewChat)),
          if (widget.canResume)
            FilledButton(onPressed: submit(_Destination.currentChat), child: Text(l.catalogCurrentChat)),
        ],
      ],
    );
  }
}
