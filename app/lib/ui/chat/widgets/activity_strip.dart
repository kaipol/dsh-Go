// The live activity pill above the composer: current work, narration, rotating
// tips, turn time and optional todo progress.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../state/chat_state.dart';
import '../../../state/run_pulse.dart';
import '../../../ui_config/ui_config.dart' show UiHideItem, uiHiddenProvider;
import '../../common/fluid_bits.dart';
import '../../common/text_shimmer.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../activity_copy.dart';
import '../dock/dock_pill.dart';
import '../run_info.dart';
import 'live_clock.dart';

/// 长按几秒内换成这一步的用时和估算速度。
///
/// 只订阅 [runActivityOf] 的结果(值相等不重建)和 [RunPulse](换档、压缩
/// 开始结束时才通知);走秒和文案轮换只重建文字那一段。
class ActivityStripSlot extends ConsumerWidget {
  const ActivityStripSlot({super.key, required this.sessionId, this.onTap, this.todoProgress = true});

  final String sessionId;
  final VoidCallback? onTap;

  /// See [ActivityStrip.todoProgress].
  final bool todoProgress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hideStrip = ref.watch(uiHiddenProvider(UiHideItem.activityStrip));
    final showTokens = !ref.watch(uiHiddenProvider(UiHideItem.tokenCount));
    final activity = ref.watch(runActivityProvider(sessionId));
    final pulse = ref.watch(runPulseProvider(sessionId));
    return ListenableBuilder(
      listenable: pulse,
      builder: (context, _) {
        final compacting = pulse.compactingSince;
        final shown = hideStrip
            ? null
            : (compacting != null ? compactionActivity(ref.read(chatProvider(sessionId)), compacting) : activity);
        return ActivityStripRise(
          activity: shown,
          // 等你时最慢的一档(0),不停下。
          speedLevel: shown == null || shown.waiting || shown.kind == ActivityKind.stopping ? 0 : pulse.level,
          tokensPerSecond: () => pulse.tokensPerSecond,
          onTap: onTap,
          todoProgress: todoProgress,
          showTokens: showTokens,
        );
      },
    );
  }
}

/// The activity strip in its place above the composer, for any conversation
/// (DSH's, an external agent's): [activity] null sinks it, a new one raises it.
///
/// 出现时胶囊从输入条背后升起,收起时沉回去:插槽高度跟着动画走(列表的
/// 底边距随之变化),胶囊本身始终整颗画出、不裁不淡。露在插槽外的下半截
/// 被后画的输入条盖住,隔着它的毛玻璃只看得到一团模糊,不会和后面的消息
/// 文字叠在一起,也没有被裁出来的硬边。
class ActivityStripRise extends StatefulWidget {
  const ActivityStripRise({
    super.key,
    required this.activity,
    this.speedLevel = 1,
    this.tokensPerSecond,
    this.onTap,
    this.todoProgress = true,
    this.showTokens = true,
    this.operatingSystem,
  });

  /// Null: nothing runs.
  final RunActivity? activity;

  /// See [ActivityStrip.speedLevel]; kept from the last activity while it sinks.
  final int speedLevel;
  final double Function()? tokensPerSecond;
  final VoidCallback? onTap;

  /// See [ActivityStrip.todoProgress].
  final bool todoProgress;

  /// See [ActivityStrip.showTokens].
  final bool showTokens;
  final String? operatingSystem;

  @override
  State<ActivityStripRise> createState() => _ActivityStripRiseState();
}

class _ActivityStripRiseState extends State<ActivityStripRise> with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(vsync: this, duration: AppMotion.standard)
    ..addStatusListener(_onStatus);
  // Sinking decelerates too (not the rise played backwards), in step with
  // the reply actions and new rows that grow while it sinks.
  late final CurvedAnimation _height = CurvedAnimation(
    parent: _rise,
    curve: AppMotion.std,
    reverseCurve: AppMotion.std.flipped,
  );

  /// The last activity shown, kept on screen while the strip sinks away.
  RunActivity? _last;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rise.duration = AppMotion.of(context, AppMotion.standard);
  }

  @override
  void dispose() {
    _height.dispose();
    _rise.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed) return;
    // May fire inside build (no animations: sinking ends at once).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rise.isDismissed) setState(() => _last = null);
    });
  }

  /// Starts rising / sinking right away, from build: its clock then counts
  /// from this frame, like the reply actions and the "发送中" line that
  /// start in didUpdateWidget, so they all move in step.
  void _drive(bool visible) {
    final status = _rise.status;
    final going = visible
        ? status != AnimationStatus.forward && status != AnimationStatus.completed
        : status != AnimationStatus.reverse && status != AnimationStatus.dismissed;
    if (!going) return;
    visible ? _rise.forward() : _rise.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.activity;
    if (shown != null) _last = shown;
    _drive(shown != null);
    final strip = _last;
    if (strip == null) return const SizedBox(width: double.infinity);
    return AnimatedBuilder(
      animation: _height,
      builder: (context, child) => Align(alignment: Alignment.topCenter, heightFactor: _height.value, child: child),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: DockCardFace(
          stadium: true,
          child: ActivityStrip(
            activity: strip,
            tokensPerSecond: widget.tokensPerSecond,
            onTap: shown == null ? null : widget.onTap,
            todoProgress: widget.todoProgress,
            showTokens: widget.showTokens,
          ),
        ),
      ),
    );
  }
}

class ActivityStrip extends StatefulWidget {
  const ActivityStrip({
    super.key,
    required this.activity,
    this.tokensPerSecond,
    this.onTap,
    this.todoProgress = true,
    this.showTokens = true,
  });

  final RunActivity activity;

  /// Long-press reads a snapshot of the current estimated stream rate.
  final double Function()? tokensPerSecond;
  final VoidCallback? onTap;

  /// 右端的待办进度;聊天页上方有待办条时关掉,免得说两遍。
  final bool todoProgress;


  /// Whether long-press stats include token speed (`ui.json` `hide: ["tokenCount"]`).
  final bool showTokens;
  /// 长按后统计显示多久。
  static const statsFor = Duration(seconds: 4);

  @override
  State<ActivityStrip> createState() => _ActivityStripState();
}

class _ActivityStripState extends State<ActivityStrip> {
  Timer? _statsTimer;

  @override
  void dispose() {
    _statsTimer?.cancel();
    super.dispose();
  }

  void _showStats() {
    Feel.tick();
    _statsTimer?.cancel();
    _statsTimer = Timer(ActivityStrip.statsFor, () {
      if (mounted) setState(() => _statsTimer = null);
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    final a = widget.activity;
    return Semantics(
      button: widget.onTap != null,
      label: '${a.title} ${a.detail}',
      onTapHint: l10n.chatViewTurnTrace,
      onTap: widget.onTap,
      onLongPress: _showStats,
      excludeSemantics: true,
      child: GlassSurface(
        tier: GlassTier.chrome,
        stadium: true,
        // One backdrop sample with the deck's other bars (chat page).
        grouped: true,
        onTap: widget.onTap,
        onLongPress: _showStats,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Icon(AppIcons.running, size: 18, color: a.waiting ? dsh.warning : theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: LiveElapsed(
                    since: a.turnStart ?? a.since,
                    skew: a.skew,
                    builder: (context, elapsed) => _Line(
                      activity: a,
                      elapsed: elapsed,
                      stats: _statsTimer == null
                          ? null
                          : _stats(a, widget.tokensPerSecond?.call() ?? 0, showTokens: widget.showTokens),
                    ),
                  ),
                ),
                if (widget.todoProgress && a.todoTotal > 0) ...[
                  Container(
                    width: 0.5,
                    height: 14,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: theme.colorScheme.outlineVariant,
                  ),
                  TodoProgress(done: a.todoDone, total: a.todoTotal),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 长按的那几秒:这一步多久了 + 估算的出字速度。
  static String? _stats(RunActivity a, double tps, {bool showTokens = true}) {
    final since = a.since;
    final step = since == null ? null : formatClock(LiveElapsed.elapsedSince(since, a.skew));
    final speed = showTokens
        ? (tps >= 1 ? appL10n.chatTokensPerSecond(tps.round()) : appL10n.chatNoTokensStreaming)
        : null;
    final parts = [if (step != null) appL10n.chatCurrentStep(step), ?speed];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// 标题 + 第二段(工具目标 / 自述 / 文案 / 统计)+ 本轮用时。
class _Line extends StatelessWidget {
  const _Line({required this.activity, required this.elapsed, this.stats});

  final RunActivity activity;
  final Duration? elapsed;
  final String? stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = DshColors.of(context);
    final a = activity;

    // Three tiers: what (title, onSurface 600) › on what (detail, secondary)
    // › colour (narration secondary, fun copy and the clock tertiary).
    final flavor = stats != null ? null : activityFlavor(a, runClock());
    final secondary = colors.onSurfaceVariant;
    final body = theme.textTheme.bodySmall?.copyWith(height: 1.3);
    final spans = <TextSpan>[
      if (stats != null)
        TextSpan(
          text: stats,
          style: body?.copyWith(color: secondary),
        )
      else ...[
        if (a.detail.isNotEmpty)
          TextSpan(
            text: a.detail,
            style: a.detailIsCode
                ? AppType.mono(size: 12, color: secondary, height: 1.3)
                : body?.copyWith(color: secondary),
          ),
        if (flavor != null)
          TextSpan(
            text: a.detail.isNotEmpty ? ' · ${flavor.text}' : flavor.text,
            style: body?.copyWith(
              color: flavor.source == FlavorSource.narration && a.detail.isEmpty ? secondary : dsh.textTertiary,
            ),
          ),
      ],
    ];
    final second = spans.map((s) => s.text).join();

    final titleStyle = theme.textTheme.labelMedium?.copyWith(
      color: a.waiting ? dsh.warning : colors.onSurface,
      height: 1.3,
    );
    final clockStyle = AppType.tabular(
      theme.textTheme.labelSmall!.copyWith(fontSize: 12, color: a.waiting ? dsh.warning : dsh.textTertiary),
    );

    return Row(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: AppMotion.of(context, AppMotion.quick),
            // A title can recur before its old fade finishes. Let the switcher
            // key each transition separately instead of copying the title key.
            transitionBuilder: _fadeActivity,
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            child: Row(
              key: ValueKey('${a.title}\u0000$second'),
              children: [
                TextShimmer(a.title, style: titleStyle, active: !a.waiting),
                if (second.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text.rich(
                      TextSpan(children: spans),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (elapsed != null) ...[const SizedBox(width: 8), Text(formatClock(elapsed!), style: clockStyle)],
      ],
    );
  }
}

Widget _fadeActivity(Widget child, Animation<double> animation) => FadeTransition(opacity: animation, child: child);

/// `进度 3/5` + 一根 3dp 细条。
class TodoProgress extends StatelessWidget {
  const TodoProgress({super.key, required this.done, required this.total, this.barWidth = 30, this.showLabel = true});

  final int done;
  final int total;
  final double barWidth;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = DshColors.of(context);
    final fraction = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final duration = AppMotion.of(context, AppMotion.standard);
    final barColor = fraction >= 1 ? dsh.success : colors.primary;
    return Semantics(
      label: l10n.chatTodoProgress(done, total),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RollingCount(
            showLabel ? l10n.chatProgress(done, total) : '$done/$total',
            style: AppType.tabular(theme.textTheme.labelSmall!.copyWith(fontSize: 12, color: dsh.textTertiary)),
          ),
          const SizedBox(width: 7),
          Container(
            width: barWidth,
            height: 3,
            alignment: Alignment.centerLeft,
            decoration: ShapeDecoration(color: colors.onSurface.withValues(alpha: 0.10), shape: const StadiumBorder()),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: duration,
              curve: AppMotion.std,
              builder: (context, value, _) => FractionallySizedBox(
                widthFactor: value,
                child: AnimatedContainer(
                  duration: duration,
                  curve: AppMotion.std,
                  height: 3,
                  decoration: ShapeDecoration(color: barColor, shape: const StadiumBorder()),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
