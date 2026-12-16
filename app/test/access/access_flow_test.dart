// First-run Android access selection and its remaining file/phone flows.

import 'package:dsh_app/state/access_state.dart';
import 'package:dsh_app/ui/access/access_pick_page.dart';
import 'package:dsh_app/ui/onboarding/access_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';
import 'support.dart';

const _primary = ValueKey('access-primary');

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, Widget home, FakeAccessDriver driver) async {
  usePhoneSurface(tester);
  await tester.pumpWidget(goldenApp(home: home, brightness: Brightness.light, overrides: accessOverrides(driver)));
  await _frames(tester);
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.tap(find.text(text).last);
  await _frames(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('first-run pick offers only file access, phone control and background', (tester) async {
    await _pump(tester, AccessPickPage(onPicked: (_, _) {}, onSkip: () {}), FakeAccessDriver(offPhone));
    for (final title in ['读写手机里的文件', '手机操控', '后台持续运行']) {
      expect(find.text(title), findsOneWidget);
    }
    for (final removed in ['桌宠与悬浮窗', '语音输入', '回复提醒', '系统操作']) {
      expect(find.text(removed), findsNothing, reason: removed);
    }
    expect(tester.widget<FilledButton>(find.byKey(_primary)).onPressed, isNull);
  });

  testWidgets('phone control asks for disclosure and confirmation mode before selection', (tester) async {
    var selected = <AccessFeature>{};
    await _pump(
      tester,
      AccessPickPage(onPicked: (features, _) => selected = features, onSkip: () {}),
      FakeAccessDriver(offPhone),
    );
    await _tapText(tester, '手机操控');
    expect(find.text('开启手机操控前'), findsOneWidget);
    await _tapText(tester, '同意并开启');
    await _tapText(tester, '关键步骤先问我');
    await _tapText(tester, '继续');
    await tester.tap(find.byKey(_primary));
    expect(selected, {AccessFeature.phone});
  });

  testWidgets('file access explains the permission before it can be selected', (tester) async {
    await _pump(tester, AccessStepPage(onDone: () {}), FakeAccessDriver(offPhone));
    await _tapText(tester, '读写手机里的文件');
    expect(find.text('让 AI 访问手机文件？'), findsOneWidget);
    expect(find.text('AI 能读取和修改相册、下载、文档等手机文件。'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('risk-confirm')));
    await _frames(tester);
    expect(tester.getSemantics(find.text('读写手机里的文件')), isSemantics(isChecked: true, hasCheckedState: true));
  });
}
