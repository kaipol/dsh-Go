// The agent's live activity: one Android ongoing notification promoted as a Live Update.
// Phone control remains native and takes priority over this agent activity.

import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import 'chat_alerts.dart' show alertTitle;

/// The notification currently shown for agent work. Equal values are not pushed again.
@immutable
class LiveActivity {
  const LiveActivity({
    required this.kind,
    required this.title,
    required this.text,
    required this.chip,
    required this.publicText,
    this.sinceMs,
    this.sessionId,
    this.host,
    this.hasActiveRuns,
    this.badgeCount,
  });

  final LiveActivityKind kind;
  final String title;
  final String text;
  final String chip;
  final String publicText;
  final int? sinceMs;
  final String? sessionId;
  final String? host;
  final bool? hasActiveRuns;
  final int? badgeCount;

  bool get busy => kind == LiveActivityKind.running;
  bool get ending => kind == LiveActivityKind.done || kind == LiveActivityKind.failed;

  Map<String, Object?> toMap() => {
    'kind': kind.name,
    'title': title,
    'text': text,
    'chip': chip,
    'publicText': publicText,
    if (sinceMs != null) 'sinceMs': sinceMs,
    if (sessionId != null) 'sessionId': sessionId,
    if (host != null) 'host': host,
    if (hasActiveRuns != null) 'hasActiveRuns': hasActiveRuns,
    if (badgeCount != null) 'badgeCount': badgeCount,
  };

  @override
  bool operator ==(Object other) =>
      other is LiveActivity &&
      other.kind == kind &&
      other.title == title &&
      other.text == text &&
      other.chip == chip &&
      other.publicText == publicText &&
      other.sinceMs == sinceMs &&
      other.sessionId == sessionId &&
      other.host == host &&
      other.hasActiveRuns == hasActiveRuns &&
      other.badgeCount == badgeCount;

  @override
  int get hashCode => Object.hash(
    kind,
    title,
    text,
    chip,
    publicText,
    sinceMs,
    sessionId,
    host,
    hasActiveRuns,
    badgeCount,
  );

  @override
  String toString() => 'LiveActivity(${kind.name} "$title" · $text)';
}

enum LiveActivityKind { running, waiting, done, failed }

LiveActivity ongoingActivity({
  required String? title,
  required String sessionId,
  required String host,
  required int running,
  required int badgeCount,
  required bool waiting,
  required bool question,
  DateTime? since,
}) {
  final l = appL10n;
  final String line = !waiting ? l.liveWorking : question ? l.commonWaitingAnswer : l.commonWaitingApproval;
  return LiveActivity(
    kind: waiting ? LiveActivityKind.waiting : LiveActivityKind.running,
    title: alertTitle(title),
    text: running > 1 ? '$line · ${l.liveRunsCount(running)}' : line,
    chip: !waiting ? l.liveChipWorking : question ? l.liveChipQuestion : l.liveChipApproval,
    publicText: waiting ? l.livePublicWaiting : l.livePublicRunning,
    sinceMs: since?.millisecondsSinceEpoch,
    sessionId: sessionId,
    host: host,
    hasActiveRuns: running != 0,
    badgeCount: badgeCount,
  );
}
