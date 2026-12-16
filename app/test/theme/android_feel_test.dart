import 'package:dsh_app/ui/common/app_sheet.dart';
import 'package:dsh_app/ui/common/overscroll_forwarder.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:dsh_app/ui/theme/motion.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';

const _page = Key('page');
const _open = Key('open');

const _screen = 400.0;
const _statusBar = 59.0;

Widget _app({required bool fluid}) => MaterialApp(
  theme: buildLightTheme(),
  builder: (context, child) => AppMotionScope(fluid: fluid, child: child!),
  // Every page says what the status bar should be.
  home: AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      key: _page,
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            key: _open,
            onPressed: () => showAppSheet<void>(context, builder: (_) => const SizedBox(height: 300)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  void useScreen(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(_screen, 800);
    tester.view.padding = const FakeViewPadding(top: _statusBar);
    tester.view.viewPadding = const FakeViewPadding(top: _statusBar);
    addTearDown(tester.view.reset);
  }

  testWidgets('Android keeps Material tracking, switch marks and tap feedback', (tester) async {
    for (final theme in [buildLightTheme(), buildDarkTheme()]) {
      expect(theme.textTheme.bodyMedium?.letterSpacing, isNot(0));
      expect(theme.splashFactory, isNot(NoSplash.splashFactory));
      final selected = theme.switchTheme.thumbIcon!.resolve({WidgetState.selected});
      expect(selected?.icon, AppIcons.selected);
      expect(selected?.color, isNot(Colors.transparent));
    }
  });

  testWidgets('a drag past the end of an inner scroller moves the list around it', (tester) async {
    useScreen(tester);
    final outer = ScrollController();
    addTearDown(outer.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: outer,
            children: [
              SizedBox(
                height: 200,
                child: OverscrollForwarder(
                  child: SingleChildScrollView(
                    key: const Key('inner'),
                    child: Container(height: 210, color: const Color(0xFFEEEEEE)),
                  ),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byKey(const Key('inner')), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(outer.offset, greaterThan(50));
  });

  for (final fluid in [false, true]) {
    testWidgets('the Android page stays in place under a sheet (fluid=$fluid)', (tester) async {
      useScreen(tester);
      await tester.pumpWidget(_app(fluid: fluid));
      final page = find.byKey(_page);
      final before = tester.getRect(page);
      final state = tester.state(page);
      await tester.tap(find.byKey(_open));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(tester.getRect(page), before);
      await tester.tapAt(const Offset(_screen / 2, 100));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.getRect(page), before);
      expect(tester.state(page), same(state));
    });
  }
}
