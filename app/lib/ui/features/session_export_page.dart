// Native mirror of the official session-log download
// (`dsh-session-log-export`: the session header's "下载 Session 日志" and
// `/export`): the conversation tree as a ZIP, saved to Downloads.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/connection_state.dart';
import '../../state/session_export.dart';
import '../common/list_page_row.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'feature_widgets.dart';
import '../common/brief_notice.dart';

class SessionExportPage extends ConsumerStatefulWidget {
  const SessionExportPage({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SessionExportPage> createState() => _SessionExportPageState();
}

class _SessionExportPageState extends ConsumerState<SessionExportPage> {
  bool _busy = false;

  Future<void> _save() async {
    final l10n = context.l10n;
    if (_busy) return;
    setState(() => _busy = true);
    final exporter = ref.read(sessionLogExporterProvider);
    try {
      final where = await exporter.saveToDownloads(widget.sessionId);
      if (mounted) {
        showBriefNotice(context, l10n.featuresExportSavedTo(where));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(sessionExportErrorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget? get _spinner => _busy
      ? const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2, strokeCap: StrokeCap.round),
        )
      : null;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connected = ref.watch(activeConnectionProvider).value != null;
    final supported = ref.watch(sessionLogExporterProvider).supported;
    return AppPage.list(
      title: l10n.featuresExportTitle,
      subtitle: Text(l10n.featuresExportSubtitle),
      children: [
        if (!connected)
          const FeatureOffline()
        else if (!supported)
          FeatureMessage(
            icon: AppIcons.offline,
            title: l10n.featuresExportUnavailable,
            body: l10n.featuresExportRemoteHint,
          )
        else ...[
          ListPageCard(
            children: [
              ListPageRow(
                icon: AppIcons.download,
                title: l10n.featuresExportSaveDownloads,
                subtitle: l10n.featuresExportDownloadsHint,
                trailing: _spinner,
                chevron: !_busy,
                onTap: _busy ? null : _save,
              ),
            ],
          ),
          FeatureNote(l10n.featuresExportContents),
        ],
      ],
    );
  }
}
