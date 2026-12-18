import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'diagnostics_page.dart';
import 'settings_widgets.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) => AppPage.list(
    title: context.l10n.hubPrivacy,
    children: [
      SettingsSection(
        children: [
          ListTile(
            leading: const Icon(AppIcons.diagnostics),
            title: Text(context.l10n.phoneEngineDiagnostics),
            trailing: const Icon(AppIcons.forward),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DiagnosticsPage())),
          ),
        ],
      ),
    ],
  );
}
