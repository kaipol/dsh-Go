// Generic Android ACTION_SEND text and files for a new conversation. The native
// SharePlugin copies files into the app cache before handing them to Dart.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'native_inbox.dart';

/// One shared file, copied into the app cache (readable with dart:io).
class SharedFile {
  const SharedFile({required this.path, required this.name, this.mime, this.size});

  final String path;
  final String name;
  final String? mime;
  final int? size;
}

enum ShareSkipReason { tooLarge, unreadable, tooMany }

/// A shared item that did not come through.
class SkippedShare {
  const SkippedShare(this.reason, [this.name]);

  final ShareSkipReason reason;
  final String? name;
}

/// One arrival from the Android share sheet.
class IncomingShare {
  const IncomingShare({this.text, this.subject, this.files = const [], this.skipped = const []});

  /// ACTION_SEND's text (several joined by a blank line).
  final String? text;
  final String? subject;
  final List<SharedFile> files;
  final List<SkippedShare> skipped;

  bool get isEmpty => (text == null || text!.trim().isEmpty) && files.isEmpty && skipped.isEmpty;

  /// What goes into the composer: the text, and over a bare link the page
  /// title it came with. A subject alone is left out.
  String get composedText {
    final body = text?.trim() ?? '';
    final title = subject?.trim() ?? '';
    if (body.isEmpty) return '';
    if (title.isEmpty || body.contains(title) || !_isBareLink(body)) return body;
    return '$title\n$body';
  }

  static bool _isBareLink(String text) {
    if (text.contains(RegExp(r'\s'))) return false;
    final uri = Uri.tryParse(text);
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty;
  }

  /// One native `share` call's arguments; null for anything malformed or empty.
  static IncomingShare? parse(Object? raw) {
    if (raw is! Map) return null;
    String? string(Object? value) => value is String && value.isNotEmpty ? value : null;
    final files = <SharedFile>[
      for (final file in raw['files'] is List ? raw['files'] as List : const [])
        if (file is Map && string(file['path']) != null && string(file['name']) != null)
          SharedFile(
            path: file['path'] as String,
            name: file['name'] as String,
            mime: string(file['mime']),
            size: file['size'] is int ? file['size'] as int : null,
          ),
    ];
    final skipped = <SkippedShare>[
      for (final item in raw['skipped'] is List ? raw['skipped'] as List : const [])
        if (item is Map)
          SkippedShare(switch (item['reason']) {
            'too_large' => ShareSkipReason.tooLarge,
            'too_many' => ShareSkipReason.tooMany,
            _ => ShareSkipReason.unreadable,
          }, string(item['name'])),
    ];
    final share = IncomingShare(
      text: string(raw['text']),
      subject: string(raw['subject']),
      files: files,
      skipped: skipped,
    );
    return share.isEmpty ? null : share;
  }
}

/// The native bridge: a stream of generic Android shares.
class ShareIntake extends NativeInbox<IncomingShare> {
  ShareIntake({MethodChannel? channel})
    : super(channel ?? const MethodChannel('dsh/share'), method: 'share', parse: IncomingShare.parse);

  Stream<IncomingShare> get shares => stream;
}

final shareIntakeProvider = Provider<ShareIntake>((ref) {
  final intake = ShareIntake();
  ref.onDispose(intake.dispose);
  return intake;
});
