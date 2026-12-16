import 'package:dsh_client/dsh_client.dart';

import 'fake_dsh.dart';

/// App lifecycle tests need a real mux generation and a receipt for each status change.
class SessionEventTestHost {
  SessionEventTestHost._(this._host);

  static Future<SessionEventTestHost> start() async => SessionEventTestHost._(await FakeDsh.start());

  final FakeDsh _host;
  final _clients = <DshClient>[];

  Future<DshClient> connect() async {
    final client = await DshClient.connect(
      baseUri: _host.baseUri,
      token: FakeDsh.token,
      muxOptions: const MuxOptions(autoReconnect: false),
    );
    _clients.add(client);
    return client;
  }

  void event(Map<String, Object?> value) => _host.sockets.last.event(value);

  Future<MuxEventProvenance> proof(DshClient client, {String session = 'task', bool running = false}) async {
    final receipt = client.mux.hostEventReceipts.firstWhere((r) => r.event is SessionStatusEvent);
    event({
      'type': 'emit',
      'event': 'api-session/status',
      'args': [session, running],
    });
    return (await receipt).provenance;
  }

  Future<void> close() async {
    for (final client in _clients) {
      await client.close();
    }
    await _host.close();
  }
}
