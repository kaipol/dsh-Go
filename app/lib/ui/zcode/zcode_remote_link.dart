import 'package:flutter/foundation.dart';

/// Validation outcomes are deliberately safe to show: none include the pasted URL.
enum ZCodeRemoteLinkStatus {
  valid,
  empty,
  malformed,
  unsupportedScheme,
  userInfo,
  unsupportedHost,
  unsupportedPort,
  unsupportedPath,
}

@immutable
class ZCodeRemoteLinkResult {
  const ZCodeRemoteLinkResult(this.status, [this.link]);

  final ZCodeRemoteLinkStatus status;
  final ZCodeRemoteLink? link;

  bool get isValid => status == ZCodeRemoteLinkStatus.valid;
}

@immutable
class ZCodeRemoteLink {
  const ZCodeRemoteLink._(this.raw, this.uri);

  static const hosts = {'zcode.z.ai', 'zcode.chatglm.site'};

  final String raw;
  final Uri uri;

  String get host => uri.host;

  static ZCodeRemoteLinkResult validate(String? value) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.empty);
    // Uri normalizes away an empty user-info field and default ports. Check
    // the original authority and path before constructing the navigation URI.
    final parts = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*)://([^/?#]+)([^?#]*)').firstMatch(raw);
    if (parts == null) return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.malformed);
    if (parts[1]!.toLowerCase() != 'https') {
      return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.unsupportedScheme);
    }
    final authority = parts[2]!.toLowerCase();
    if (authority.contains('@')) return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.userInfo);
    final host = authority.split(':').first;
    if (!hosts.contains(host)) return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.unsupportedHost);
    if (authority != host && authority != '$host:443') {
      return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.unsupportedPort);
    }
    if (!_allowsPath(parts[3]!)) return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.unsupportedPath);
    final uri = Uri.tryParse(raw);
    if (uri == null) return const ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.malformed);
    return ZCodeRemoteLinkResult(ZCodeRemoteLinkStatus.valid, ZCodeRemoteLink._(raw, uri));
  }

  /// A workspace may navigate within its remote v3/v4 route, but never to a
  /// different host, cleartext URL, embedded credentials, or a non-workspace path.
  bool allowsNavigation(String? value) {
    final result = validate(value);
    final target = result.link?.uri;
    return target != null && target.host.toLowerCase() == uri.host.toLowerCase();
  }

  static bool _allowsPath(String rawPath) {
    if (!rawPath.startsWith('/')) return false;
    if (rawPath.runes.any((rune) => rune <= 0x1f || (rune >= 0x7f && rune <= 0x9f)) ||
        RegExp(r'%(?:2f|5c|25)', caseSensitive: false).hasMatch(rawPath)) {
      return false;
    }
    final segments = rawPath.substring(1).split('/');
    if (segments.length < 2 || segments.first != 'remote' || !{'v3', 'v4'}.contains(segments[1])) return false;
    if (segments.skip(1).take(segments.length - 2).any((segment) => segment.isEmpty)) return false;
    for (final segment in segments) {
      final String decoded;
      try {
        decoded = Uri.decodeComponent(segment);
      } on FormatException {
        return false;
      }
      if (decoded == '.' ||
          decoded == '..' ||
          decoded.contains('/') ||
          decoded.contains('\\') ||
          decoded.contains('%') ||
          decoded.runes.any((rune) => rune <= 0x1f || (rune >= 0x7f && rune <= 0x9f))) {
        return false;
      }
    }
    return true;
  }
}
