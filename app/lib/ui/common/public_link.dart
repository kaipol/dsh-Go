import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';

final externalLinkOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);

/// Only public project links may fall back to the clipboard.
Future<void> openPublicLink(BuildContext context, WidgetRef ref, String address) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  try {
    if (await ref.read(externalLinkOpenerProvider)(Uri.parse(address))) return;
  } on Exception {
    // Some Android browsers throw instead of returning false.
  }
  var copied = true;
  try {
    await Clipboard.setData(ClipboardData(text: address));
  } on Exception {
    copied = false;
  }
  if (messenger != null && messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(copied ? l10n.shellBrowserUrlCopied : l10n.stateBrowserOpenFailed)));
  }
}
