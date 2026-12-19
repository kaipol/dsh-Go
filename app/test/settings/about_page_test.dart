import 'dart:ui' show SemanticsAction;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/update_state.dart';
import 'package:dsh_app/ui/settings/about_page.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/update/version.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fonts.dart';

class _FixedUpdate extends AppUpdateController {
  @override
  AppUpdateState build() => const AppUpdateState(current: AppVersion(1, 0, 2, build: 42));
}

const _profiles = [
  'about-author-website',
  'about-author-bilibili',
  'about-author-x',
  'about-author-github',
];

void main() {
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  Future<void> pump(WidgetTester tester, {Locale locale = AppLocale.zhCN}) async {
    AppLocale.use(locale);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appUpdateProvider.overrideWith(_FixedUpdate.new)],
        child: MaterialApp(
          theme: withTestFonts(buildLightTheme()),
          locale: locale,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: L10n.localizationsDelegates,
          home: const AboutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows version, updates, licenses and author links in every locale', (tester) async {
    for (final locale in AppLocale.supported) {
      await pump(tester, locale: locale);
      expect(find.text('1.0.2 (42)'), findsOneWidget);
      for (final key in _profiles) {
        final row = find.byKey(ValueKey(key));
        await tester.ensureVisible(row);
        expect(tester.widget<SettingsTile>(row).onTap, isNotNull);
      }
      expect(find.byKey(const ValueKey('settings-star')), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('announces author profiles as actionable links', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pump(tester, locale: AppLocale.en);
      for (final key in _profiles) {
        final row = find.byKey(ValueKey(key));
        await tester.ensureVisible(row);
        final node = tester.getSemantics(row);
        expect(node.flagsCollection.isLink, isTrue);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      }
    } finally {
      semantics.dispose();
    }
  });
}
