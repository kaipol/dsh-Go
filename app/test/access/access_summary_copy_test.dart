// The first-run summary names where Android permissions live in Settings.

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final locale in [AppLocale.zhCN, AppLocale.en]) {
    test('system-access path follows the settings hub: ${locale.languageCode}', () {
      final l10n = lookupL10n(locale);
      final path = SettingsIndex.path(SettingsIndex.entry(SettingsPageId.systemAccess), l10n).join(' › ');
      expect(path, locale == AppLocale.en ? 'Settings › General › System permissions' : '设置 › 通用 › 系统权限');
      expect(l10n.accessSummaryMessage, contains(path));
    });
  }
}
