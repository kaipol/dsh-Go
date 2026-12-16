// Light and dark activity states, rotating tips, long-press statistics and
// the compaction state from the run pulse.
// Regenerate with
// `flutter test --update-goldens test/chat/activity_strip_golden_test.dart`.

import 'package:dsh_app/state/run_pulse.dart';
import 'package:dsh_app/ui/chat/activity_copy.dart';
import 'package:dsh_app/ui/chat/run_info.dart';
import 'package:dsh_app/ui/chat/widgets/activity_strip.dart';
import 'package:dsh_app/ui/chat/widgets/live_clock.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/run_info_fixture.dart';

/// Tue 2026-10-20 15:00: no holiday, not a weekend, not night.
final now = DateTime(2026, 10, 20, 15);

/// A turn started 47 s ago whose seed does not draw the rare egg.
final turnStart = () {
  var t = now.subtract(const Duration(seconds: 47));
  while (rareTurn(t)) {
    t = t.add(const Duration(milliseconds: 1));
  }
  return t;
}();

RunActivity act(
  ActivityKind kind,
  String title, {
  String detail = '',
  bool code = false,
  Duration ago = const Duration(seconds: 9),
  String? narration,
  AfterTool? after,
  int todoDone = 0,
  int todoTotal = 0,
  bool rateLimited = false,
}) => RunActivity(
  kind: kind,
  title: title,
  detail: detail,
  detailIsCode: code,
  since: now.subtract(ago),
  turnStart: turnStart,
  narration: narration,
  after: after,
  todoDone: todoDone,
  todoTotal: todoTotal,
  rateLimited: rateLimited,
);

final states = <RunActivity>[
  act(ActivityKind.waiting, '思考中', ago: const Duration(seconds: 1)),
  act(ActivityKind.thinking, '思考中'),
  act(
    ActivityKind.thinking,
    '思考中',
    ago: const Duration(seconds: 1),
    after: (name: 'bash', command: 'flutter test test/auth', failed: true),
  ),
  act(ActivityKind.writing, '写回复中', narration: '修复登录按钮的重复提交'),
  act(ActivityKind.tool, '跑', detail: 'flutter test test/auth', code: true, todoDone: 3, todoTotal: 5),
  act(ActivityKind.tool, '改', detail: 'lib/auth/login_controller.dart', code: true),
  act(ActivityKind.approval, '等你确认', detail: '跑 flutter test test/auth'),
  act(ActivityKind.question, '等你回答', detail: '数据库用哪一个?'),
  act(ActivityKind.retry, '重试中', detail: '第 2 次', rateLimited: true),
  act(ActivityKind.compaction, '压缩上下文'),
];

Widget sheet(List<Widget> children) => Builder(
  builder: (context) => AppBackdrop(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final child in children) Padding(padding: const EdgeInsets.only(bottom: 10), child: child)],
      ),
    ),
  ),
);

Future<void> pumpSheet(WidgetTester tester, List<Widget> children, {Brightness brightness = Brightness.light}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(780, 1400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(testApp(Scaffold(body: sheet(children)), brightness: brightness));
  await pumpFrames(tester, 4);
}

void main() {
  setUpAll(loadTestFonts);

  setUp(() => runClock = () => now);
  tearDown(() => runClock = DateTime.now);

  group('behaviour', () {
    testWidgets('one line: title, copy, turn clock, todo progress', (tester) async {
      await pumpSheet(tester, [ActivityStrip(activity: states[4]), ActivityStrip(activity: states[3])]);
      expect(find.text('跑'), findsOneWidget);
      expect(find.text('flutter test test/auth'), findsOneWidget);
      expect(find.text('进度 3/5'), findsOneWidget);
      // The clock is the turn's, not the step's.
      expect(find.text('0:47'), findsNWidgets(2));
      expect(find.text('修复登录按钮的重复提交'), findsOneWidget);
      for (final strip in tester.widgetList<ActivityStrip>(find.byType(ActivityStrip))) {
        expect(tester.getSize(find.byWidget(strip)).height, 36);
      }
    });

    testWidgets('the copy holds for its window, then moves on', (tester) async {
      final a = act(ActivityKind.thinking, '思考中', ago: Duration.zero);
      await pumpSheet(tester, [ActivityStrip(activity: a)]);
      String shown() => activityFlavor(a, runClock())!.text;
      final first = shown();
      expect(find.text(first), findsOneWidget);
      for (var s = 1; s <= 3; s++) {
        runClock = () => now.add(Duration(seconds: s));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(first), findsOneWidget);
      }
      runClock = () => now.add(const Duration(seconds: 4, milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
      await pumpFrames(tester, 3);
      expect(find.text(first), findsNothing);
      expect(find.text(shown()), findsOneWidget);
    });

    testWidgets('on screen, the next window never repeats the line before (ADJ-COPY)', (tester) async {
      // A retry that starts with its turn (seed 0) used to show the same line
      // at 16 s and 20 s.
      final a = RunActivity(kind: ActivityKind.retry, title: '重试中', since: now, turnStart: now);
      runClock = () => now.add(const Duration(seconds: 12));
      await pumpSheet(tester, [ActivityStrip(activity: a)]);
      String onScreen() {
        final texts = [
          for (final line in retryPhrases)
            if (find.text(line).evaluate().isNotEmpty) line,
        ];
        expect(texts, hasLength(1));
        return texts.single;
      }

      var before = onScreen();
      for (var s = 13; s <= 40; s++) {
        runClock = () => now.add(Duration(seconds: s, milliseconds: 100));
        await tester.pump(const Duration(seconds: 1));
        await pumpFrames(tester, 3);
        final here = onScreen();
        if (s % 4 == 0) {
          expect(here, isNot(before), reason: 'window starting at $s s');
        } else {
          expect(here, before, reason: 'inside the window, at $s s');
        }
        before = here;
      }
    });

    testWidgets('long-press: this step and the speed, for a few seconds', (tester) async {
      var taps = 0;
      await pumpSheet(tester, [ActivityStrip(activity: states[3], tokensPerSecond: () => 86.4, onTap: () => taps++)]);
      await tester.longPress(find.byType(ActivityStrip));
      await pumpFrames(tester, 3);
      expect(find.text('这一步 0:09 · 约 86 tokens/秒'), findsOneWidget);
      await tester.pump(ActivityStrip.statsFor);
      await pumpFrames(tester, 3);
      expect(find.textContaining('tokens/秒'), findsNothing);
      expect(find.text('修复登录按钮的重复提交'), findsOneWidget);
      await tester.tap(find.byType(ActivityStrip));
      expect(taps, 1);
    });

    testWidgets('the slot reads stream speed and compaction from the pulse', (tester) async {
      final pulse = RunPulse();
      addTearDown(pulse.dispose);
      final harness = ChatHarness(session: 's1', states: {'s1': runInfoState()});
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(780, 400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          const Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ActivityStripSlot(sessionId: 's1'),
            ),
          ),
          overrides: [...harness.overrides, runPulseProvider('s1').overrideWithValue(pulse)],
        ),
      );
      await pumpFrames(tester, 3);
      expect(find.text('跑'), findsOneWidget);
      expect(find.byIcon(AppIcons.running), findsOneWidget);
      expect(tester.widget<ActivityStrip>(find.byType(ActivityStrip)).tokensPerSecond!(), pulse.tokensPerSecond);

      pulse.observe(UnknownEvent(70, runInfoTestDispatched, 'compaction/start', const {}));
      await pumpFrames(tester, 3);
      expect(find.text('压缩上下文'), findsOneWidget);
      pulse.observe(UnknownEvent(71, runInfoTestDispatched, 'compaction/end', const {}));
      await pumpFrames(tester, 3);
      expect(find.text('跑'), findsOneWidget);
    });

    testWidgets('tip slot stays one 36dp line', (tester) async {
      final a = act(ActivityKind.thinking, '思考中', ago: const Duration(seconds: 5));
      await pumpSheet(tester, [ActivityStrip(activity: a)]);
      final expected = activityFlavor(a, now)!;
      expect(expected.source, FlavorSource.tip);
      expect(tipPhrases, contains(expected.text));
      expect(find.text(expected.text), findsOneWidget);
      expect(tester.getSize(find.byType(ActivityStrip)).height, 36);
    });
  });

  for (final brightness in Brightness.values) {
    final suffix = brightness == Brightness.dark ? 'dark' : 'light';

    group('goldens ($suffix)', () {
      testWidgets('states', (tester) async {
        await pumpSheet(tester, [
          for (final activity in states) ActivityStrip(activity: activity),
        ], brightness: brightness);
        await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/activity_strip_states_$suffix.png'));
      });
    });
  }
}
