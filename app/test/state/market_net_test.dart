import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/state/market_net.dart';
import 'package:dsh_app/state/plugins_state.dart' show npmIntegrityProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RegistryClient extends Fake implements HttpClient {
  _RegistryClient(this.port, this.requests);

  final int port;
  final List<Uri> requests;
  final _http = HttpClient();

  @override
  set connectionTimeout(Duration? timeout) => _http.connectionTimeout = timeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    requests.add(url);
    return _http.getUrl(url.replace(scheme: 'http', host: '127.0.0.1', port: port));
  }

  @override
  void close({bool force = false}) => _http.close(force: force);
}

class _FakeMarketNet implements MarketNet {
  final requests = <(String, String)>[];

  @override
  Future<NpmFacts?> npmFacts(String name, String version) async {
    requests.add((name, version));
    return const NpmFacts(integrity: 'sha512-test');
  }
}

void main() {
  test('reads scoped npm version facts and falls back to the next registry', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final paths = <List<String>>[];
    var attempts = 0;
    server.listen((request) {
      paths.add(request.uri.pathSegments);
      final response = request.response;
      if (attempts++ == 0) {
        response.statusCode = HttpStatus.notFound;
      } else {
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'dist': {'integrity': 'sha512-abc', 'unpackedSize': 1234},
            '_npmUser': {'name': 'publisher'},
            'description': 'A test plugin',
          }),
        );
      }
      unawaited(response.close());
    });

    final urls = <Uri>[];
    final net = HttpMarketNet(client: () => _RegistryClient(server.port, urls));
    final facts = await net.npmFacts('@dsh-go/media', '1.2.0');

    expect(urls.map((url) => url.host), ['registry.npmjs.org', 'registry.npmmirror.com']);
    expect(paths, [
      ['@dsh-go/media', '1.2.0'],
      ['@dsh-go/media', '1.2.0'],
    ]);
    expect(facts?.integrity, 'sha512-abc');
    expect(facts?.publisher, 'publisher');
    expect(facts?.unpackedSize, 1234);
    expect(facts?.description, 'A test plugin');
  });

  test('plugin market integrity reads use the isolated market network', () async {
    final net = _FakeMarketNet();
    final container = ProviderContainer(overrides: [marketNetProvider.overrideWithValue(net)]);
    addTearDown(container.dispose);

    expect(await container.read(npmIntegrityProvider)('@dsh-go/media', '1.2.0'), 'sha512-test');
    expect(net.requests, [('@dsh-go/media', '1.2.0')]);
  });
}
