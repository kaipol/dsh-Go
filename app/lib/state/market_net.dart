import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the registry says about one npm version.
class NpmFacts {
  const NpmFacts({this.integrity, this.publisher, this.unpackedSize, this.description});

  final String? integrity;
  final String? publisher;
  final int? unpackedSize;
  final String? description;
}

abstract interface class MarketNet {
  Future<NpmFacts?> npmFacts(String name, String version);
}

class HttpMarketNet implements MarketNet {
  HttpMarketNet({HttpClient Function()? client}) : _client = client ?? HttpClient.new;

  final HttpClient Function() _client;
  static const registries = ['https://registry.npmjs.org', 'https://registry.npmmirror.com'];

  @override
  Future<NpmFacts?> npmFacts(String name, String version) async {
    final path = '${Uri.encodeComponent(name).replaceAll('%40', '@')}/${Uri.encodeComponent(version)}';
    for (final registry in registries) {
      final http = _client()..connectionTimeout = const Duration(seconds: 6);
      try {
        final request = await http.getUrl(Uri.parse('$registry/$path'));
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close().timeout(const Duration(seconds: 6));
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          continue;
        }
        final text = await _read(response, 2 * 1024 * 1024).timeout(const Duration(seconds: 6));
        final json = jsonDecode(text);
        if (json is! Map) continue;
        final dist = json['dist'];
        final user = json['_npmUser'];
        return NpmFacts(
          integrity: dist is Map && dist['integrity'] is String ? dist['integrity'] as String : null,
          publisher: user is Map && user['name'] is String ? user['name'] as String : null,
          unpackedSize: dist is Map && dist['unpackedSize'] is int ? dist['unpackedSize'] as int : null,
          description: json['description'] is String ? json['description'] as String : null,
        );
      } on Object {
        continue;
      } finally {
        http.close(force: true);
      }
    }
    return null;
  }

  static Future<String> _read(HttpClientResponse response, int limit) async {
    final buffer = StringBuffer();
    await for (final chunk in response.transform(utf8.decoder)) {
      if (buffer.length + chunk.length > limit) throw const HttpException('response too large');
      buffer.write(chunk);
    }
    return buffer.toString();
  }
}

final marketNetProvider = Provider<MarketNet>((ref) => HttpMarketNet());
