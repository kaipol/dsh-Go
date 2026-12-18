import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../notify/live_activity.dart';
import 'appearance_state.dart';
import 'connection_state.dart';
import 'hosts_state.dart';
import 'locale_state.dart';
import 'notify_state.dart';
import 'session_attention_state.dart';
import 'sessions_state.dart';

// Only the live Host owns these ids. Cached rows from another Host must never
// become tappable notifications after a switch or a disconnect.
final liveActivityProvider = Provider<LiveActivity?>((ref) {
  ref.watch(appLanguageProvider);
  if (ref.watch(activeConnectionProvider).asData?.value == null) return null;
  final rows = ref.watch(sessionsProvider).asData?.value;
  if (rows == null) return null;
  final pending = ref.watch(pendingInteractionsProvider);
  final prefs = ref.watch(notifyPrefsProvider);
  final waiting = pending.entries.where((e) => e.value == PendingKind.question ? prefs.question : prefs.approval);
  final runs = {for (final s in rows) if (s.running) s.parentSessionId ?? s.sessionId};
  final ids = {...waiting.map((e) => e.key), ...runs};
  if (ids.isEmpty) return null;
  final id = ids.first;
  final row = rows.where((s) => s.sessionId == id).firstOrNull;
  return ongoingActivity(
    title: row?.title,
    host: ref.watch(activeHostProvider).encode(),
    sessionId: id,
    waiting: waiting.isNotEmpty,
    question: pending[id] == PendingKind.question,
    running: runs.length,
    badgeCount: ids.length - 1,
  );
});

final livePushProvider = Provider<LivePush>((ref) {
  ref.watch(appLanguageProvider);
  final enabled = ref.watch(notifyPrefsProvider.select((p) => p.enabled && p.live));
  return LivePush(
    enabled: enabled,
    activity: enabled ? ref.watch(liveActivityProvider) : null,
    locale: AppLocale.isEnglish ? 'en' : 'zh',
    accentArgb: ref.watch(accentProvider).seed.toARGB32(),
  );
});

final liveActivityBridgeProvider = Provider<void>((ref) {
  final channel = ref.read(notifyChannelProvider);
  ref.listen(livePushProvider, (previous, next) {
    if (previous?.enabled == next.enabled && previous?.activity == next.activity &&
        previous?.locale == next.locale && previous?.accentArgb == next.accentArgb) {
      return;
    }
    unawaited(channel.live(next));
  }, fireImmediately: true);
});

final liveSystemStatusProvider = FutureProvider<LiveSystemStatus>(
  (ref) => ref.watch(notifyChannelProvider).liveStatus(fresh: true),
);
