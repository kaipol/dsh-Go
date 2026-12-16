import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/notify_state.dart';
import '../phone/phone_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'settings_widgets.dart';

mixin _RefreshOnResume<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.invalidate(notifySystemStatusProvider));
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }
}

class NotificationSettingsTile extends ConsumerStatefulWidget {
  const NotificationSettingsTile({super.key, this.tint = 3});

  final int tint;

  @override
  ConsumerState<NotificationSettingsTile> createState() => _NotificationSettingsTileState();
}

class _NotificationSettingsTileState extends ConsumerState<NotificationSettingsTile>
    with _RefreshOnResume<NotificationSettingsTile> {
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = DshColors.of(context);
    final prefs = ref.watch(notifyPrefsProvider);
    final system = ref.watch(notifySystemStatusProvider).value ?? const NotifySystemStatus();
    final value = !prefs.enabled
        ? Text(l10n.pluginsTurnedOff, style: TextStyle(color: colors.textTertiary))
        : !system.allOpen
        ? Text(
            system.enabled ? l10n.pluginsNotificationsPartlyBlocked : l10n.pluginsNotificationsBlocked,
            style: TextStyle(color: colors.warning),
          )
        : Text(l10n.pluginsTurnedOn);
    return SettingsTile(
      icon: AppIcons.notificationsOn,
      tint: widget.tint,
      spot: SettingsIndex.entry(SettingsPageId.notifications),
      value: value,
      onTap: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationSettingsPage())),
    );
  }
}

class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() => _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends ConsumerState<NotificationSettingsPage>
    with _RefreshOnResume<NotificationSettingsPage> {
  void _settingsFailed() =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.pluginsNotificationSettingsFailed)));

  Future<void> _openSystem({String? channel}) async {
    if (!await ref.read(notifyChannelProvider).openSettings(channel: channel)) _settingsFailed();
  }

  Widget? _systemNote(NotifySystemStatus system) {
    if (system.allOpen) return null;
    final String title;
    final String text;
    String? channel;
    if (!system.enabled) {
      title = appL10n.pluginsSystemNotificationsOff;
      text = appL10n.pluginsBackgroundNoAlerts;
    } else if (!system.attention) {
      title = appL10n.pluginsApprovalNotificationsOff;
      text = appL10n.pluginsBackgroundNoApprovalAlerts;
      channel = 'attention';
    } else {
      title = appL10n.pluginsDoneNotificationsOff;
      text = appL10n.pluginsBackgroundNoDoneAlerts;
      channel = 'done';
    }
    return PhoneNote(
      tone: NoteTone.warn,
      icon: AppIcons.notificationsOff,
      title: title,
      text: text,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      action: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: DshColors.of(context).onWarningContainer,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 0),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(AppIcons.forward, size: 16),
        onPressed: () => unawaited(_openSystem(channel: channel)),
        label: Text(appL10n.pluginsTurnOn),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prefs = ref.watch(notifyPrefsProvider);
    final notifier = ref.read(notifyPrefsProvider.notifier);
    final system = ref.watch(notifySystemStatusProvider).value ?? const NotifySystemStatus();
    final on = prefs.enabled;

    return AppPage.list(
      title: l10n.pluginsNotifications,
      subtitle: Text(l10n.pluginsNotificationsDescription),
      children: [
        ?_systemNote(system),
        SettingsSection(
          children: [
            SettingsSwitchTile(
              spot: Spots.notifyEnabled,
              subtitle: l10n.pluginsNotificationsAndBanners,
              value: on,
              onChanged: (v) => unawaited(notifier.setEnabled(v)),
            ),
          ],
        ),
        SettingsSection(
          title: l10n.pluginsAlerts,
          footer: Text(l10n.pluginsRemoteAlertsRequirement),
          children: [
            SettingsSwitchTile(
              spot: Spots.notifyDone,
              subtitle: l10n.pluginsReplyPreview,
              value: prefs.done,
              onChanged: on ? (v) => unawaited(notifier.setDone(v)) : null,
            ),
            SettingsSwitchTile(
              spot: Spots.notifyFailed,
              subtitle: l10n.pluginsErrorOrStoppedDescription,
              value: prefs.failed,
              onChanged: on ? (v) => unawaited(notifier.setFailed(v)) : null,
            ),
            SettingsSwitchTile(
              spot: Spots.notifyApproval,
              subtitle: l10n.pluginsApprovalDescription,
              value: prefs.approval,
              onChanged: on ? (v) => unawaited(notifier.setApproval(v)) : null,
            ),
            SettingsSwitchTile(
              spot: Spots.notifyQuestion,
              subtitle: l10n.pluginsQuestionsDescription,
              value: prefs.question,
              onChanged: on ? (v) => unawaited(notifier.setQuestion(v)) : null,
            ),
          ],
        ),
        SettingsSection(
          title: l10n.pluginsSystemSettings,
          footer: Text(l10n.pluginsLockScreenPrivacy),
          children: [
            SettingsTile(
              spot: Spots.notifySystem,
              subtitle: l10n.pluginsEnableFloatingNotifications,
              onTap: () => unawaited(_openSystem()),
            ),
          ],
        ),
      ],
    );
  }
}
