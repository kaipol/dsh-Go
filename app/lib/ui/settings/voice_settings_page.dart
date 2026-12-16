import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../speech/speech_settings.dart';
import '../../speech/speech_voice_source.dart';
import '../shell/page_frame.dart';
import '../speech/speech_voice_page.dart';
import '../theme/app_icons.dart';
import 'settings_widgets.dart';

String speechVoiceLabel(L10n l10n, SpeechVoiceSettings? voice) => switch (voice) {
  null => '',
  SpeechVoiceSettings(source: SpeechVoiceSource.deepseek, deepseekVoice: 'tide') =>
    '${l10n.speechVoiceDeepseek} · ${l10n.speechVoiceTideShort}',
  SpeechVoiceSettings(source: SpeechVoiceSource.deepseek) =>
    '${l10n.speechVoiceDeepseek} · ${l10n.speechVoiceStellaShort}',
  SpeechVoiceSettings(source: SpeechVoiceSource.system) => l10n.speechVoiceSystem,
  SpeechVoiceSettings(source: SpeechVoiceSource.preset) => voice.presetInfo.name,
  SpeechVoiceSettings(source: SpeechVoiceSource.openai) => l10n.speechVoiceOpenai,
  SpeechVoiceSettings(source: SpeechVoiceSource.custom) => l10n.speechVoiceCustom,
};

class VoiceSettingsTile extends ConsumerWidget {
  const VoiceSettingsTile({super.key, this.tint = 0});
  final int tint;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsTile(
    key: const ValueKey('settings-voice'),
    icon: AppIcons.readAloud,
    tint: tint,
    spot: SettingsIndex.entry(SettingsPageId.voice),
    value: Text(speechVoiceLabel(context.l10n, ref.watch(speechVoiceSettingsProvider))),
    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const VoiceSettingsPage())),
  );
}

class VoiceSettingsPage extends ConsumerWidget {
  const VoiceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage.list(
    title: context.l10n.voiceSettingsTitle,
    children: [
      SettingsSection(
        title: context.l10n.speechReadSection,
        footer: Text(context.l10n.speechReadFooter),
        children: [
          SettingsTile(
            key: const ValueKey('speech-voice'),
            icon: AppIcons.readAloud,
            tinted: false,
            spot: SettingsIndex.entry(SettingsPageId.voiceReading),
            value: Text(speechVoiceLabel(context.l10n, ref.watch(speechVoiceSettingsProvider))),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SpeechVoicePage())),
          ),
        ],
      ),
    ],
  );
}
