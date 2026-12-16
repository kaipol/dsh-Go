import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/chat/widgets/image_actions.dart';
import 'package:dsh_app/ui/settings/voice_settings_page.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => ProviderScope(
  child: MaterialApp(
    theme: buildLightTheme(),
    locale: AppLocale.zhCN,
    supportedLocales: AppLocale.supported,
    localizationsDelegates: L10n.localizationsDelegates,
    home: home,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a refused save asks for storage on Android', (tester) async {
    expect(gallerySaveErrorText('permission'), appL10n.chatImageStorageDenied);
  });

  testWidgets('reading settings offer a playback voice', (tester) async {
    await tester.pumpWidget(_app(const VoiceSettingsPage()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('speech-voice')), findsOneWidget);
    expect(find.text(appL10n.speechReadFooter), findsOneWidget);
  });
}
