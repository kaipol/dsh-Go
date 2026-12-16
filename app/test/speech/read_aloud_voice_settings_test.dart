import 'package:dsh_app/l10n/gen/app_localizations.dart';
import 'package:dsh_app/speech/speech_settings.dart';
import 'package:dsh_app/speech/speech_voice_source.dart';
import 'package:dsh_app/ui/speech/speech_voice_page.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('read-aloud offers all voice sources and remembers the selected voice', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final store = container.read(speechVoiceSettingsProvider.notifier);
    expect((await store.ready()).source, SpeechVoiceSource.deepseek);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          locale: const Locale('zh'),
          home: const SpeechVoicePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final source in ['deepseek', 'system', 'preset', 'openai', 'custom']) {
      expect(find.byKey(ValueKey('voice-source-$source')), findsOneWidget);
    }
    final tide = find.byKey(const ValueKey('voice-deepseek-tide'));
    await tester.ensureVisible(tide);
    await tester.pumpAndSettle();
    await tester.tap(tide);
    await tester.pumpAndSettle();
    expect((await store.ready()).deepseekVoice, 'tide');
    await tester.pumpWidget(const SizedBox());
  });
}
