import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';

import '../../diagnostics/redact.dart';
import 'zcode_remote_link.dart';

final _workspaceLinks = RegExp(
  r'https?://(?:zcode\.z\.ai|zcode\.chatglm\.site)(?::443)?/remote/\S+',
  caseSensitive: false,
);

String handoffText(String text) =>
    redactDiagnostics(text.replaceAll(_workspaceLinks, redactionMark), truncateLongLines: false).trim();

/// Keep the last user turn and its replies, never tool results, reasoning,
/// attachments, automatic inputs or partially streamed text.
String latestDshTurn(List<ChatItem> items, {required String user, required String assistant}) {
  final replies = <String>[];
  for (final item in items.reversed) {
    if (item is UserChatItem) {
      if (item.sourceKind != 'user') return '';
      final question = handoffText(item.text);
      return [if (question.isNotEmpty) '$user\n$question', ...replies.reversed].join('\n\n');
    }
    if (item is AssistantChatItem && !item.streaming && !item.interrupted && !item.screenLine) {
      final text = handoffText(item.text);
      if (text.isNotEmpty) replies.add('$assistant\n$text');
    }
  }
  return '';
}

/// Android's evaluateJavascript returns JSON-encoded strings.
String decodeZCodeSelection(Object result) {
  if (result is! String || !result.startsWith('"')) return '';
  final value = jsonDecode(result);
  return value is String ? handoffText(value) : '';
}

/// Recheck the top-level workspace in the same JS turn as the action. Never
/// locate a composer by guessing at selectors or submit the form.
String workspaceAction(ZCodeRemoteLink link, {String? draft}) {
  final action = draft == null
      ? 'return window.getSelection()?.toString() || "";'
      : '''
    const editor = document.activeElement;
    if (!editor || !editor.getClientRects().length ||
        !(editor.isContentEditable || (editor instanceof HTMLTextAreaElement && !editor.readOnly && !editor.disabled))) {
      return false;
    }
    return document.execCommand('insertText', false, ${jsonEncode(draft)});
  ''';
  return '''(() => {
    if (location.origin !== ${jsonEncode(link.uri.origin)} || !/^\\/remote\\/v[34](?:\\/|\$)/.test(location.pathname)) return false;
    $action
  })()''';
}
