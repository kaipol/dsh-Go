import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/state/artifact_files.dart';
import 'package:dsh_app/state/artifacts.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/image_snapshots.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('test/image-snapshot-export');
const _session = 'session';

Artifact _image(int turn, {bool snapshot = true}) =>
    Artifact(path: '/workspace/chart.png', origin: ArtifactOrigin.linked, turn: turn, snapshotImage: snapshot);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory support;
  late Directory cache;
  late File source;
  late DshClient client;
  late ImageSnapshots snapshots;
  final calls = <({String action, String path, String name, String mime, List<int> bytes})>[];
  Future<void> Function(String method, String path)? native;

  Future<void> record(String action, String path, String name, String mime) async {
    calls.add((action: action, path: path, name: name, mime: mime, bytes: await File(path).readAsBytes()));
    await native?.call(action, path);
  }

  ArtifactFiles files() => ArtifactFiles(
    connection: HostConnection(client: client, hostId: 'local', isLocal: true),
    channel: const FilesChannel(_channel),
    cacheRoot: () async => cache,
    snapshots: snapshots,
  );

  Future<void> overwrite(String text) async {
    await source.writeAsString(text, flush: true);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('snapshot-export-');
    support = await Directory('${root.path}/support').create();
    cache = await Directory('${root.path}/cache').create();
    final workspace = await Directory('${root.path}/workspace').create();
    source = File('${workspace.path}/chart.png');
    await overwrite('old image');
    client = DshClient(DshConnection(Uri.parse('http://127.0.0.1:9')));
    snapshots = ImageSnapshots(root: () async => support);
    calls.clear();
    native = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      final args = (call.arguments as Map).cast<String, Object?>();
      if (call.method == 'resolveGuest') return source.path;
      if (call.method != 'open' && call.method != 'saveToDownloads') {
        throw StateError('Unexpected native method ${call.method}');
      }
      await record(call.method, args['path'] as String, args['name'] as String, args['mime'] as String);
      if (call.method == 'saveToDownloads') return 'Download/DSH-Go/${args['name']}';
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    await client.close();
    await root.delete(recursive: true);
  });

  test('open and save keep the durable turn snapshot and original file name', () async {
    final artifacts = files();
    final old = _image(1);
    final durable = await artifacts.materialize(_session, old);
    expect(durable.path, startsWith('${support.path}/image-snapshots/'));
    await overwrite('current image');
    await artifacts.open(_session, old, chooser: true);
    expect(await artifacts.saveToDownloads(_session, old), 'Download/DSH-Go/chart.png');

    expect(calls.map((call) => call.action), ['open', 'saveToDownloads']);
    for (final call in calls) {
      expect(call.name, 'chart.png');
      expect(call.mime, 'image/png');
      expect(call.bytes, utf8.encode('old image'));
      expect(call.path, durable.path);
    }
    expect(await durable.readAsString(), 'old image');
    expect(await source.readAsString(), 'current image');
  });

  test('concurrent turns never overwrite an older in-flight snapshot', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    native = (method, path) async {
      if (calls.length == 1) {
        expect(await File(path).exists(), isTrue);
        expect(await File(path).parent.exists(), isTrue);
        entered.complete();
        await release.future;
      }
    };
    final pending = files().open(_session, _image(1));
    late String first;
    try {
      await Future.any([
        entered.future,
        pending.then<void>((_) => throw StateError('Native boundary was not reached')),
      ]);
      first = calls.first.path;
      await overwrite('new image');
      await files().open(_session, _image(2));
      final next = calls.last.path;
      expect(next, isNot(first));
      expect(calls.last.bytes, utf8.encode('new image'));
      expect(await File(next).exists(), isTrue);
      expect(await File(first).readAsString(), 'old image');
    } finally {
      release.complete();
      await pending;
    }
    expect(await File(first).readAsString(), 'old image');
  });

  for (final action in ['open', 'saveToDownloads']) {
    test('failed $action leaves the snapshot retryable', () async {
      native = (method, path) async {
        expect(await File(path).exists(), isTrue);
        throw PlatformException(code: 'failed');
      };
      Future<void> invoke() async {
        final artifacts = files();
        switch (action) {
          case 'open':
            await artifacts.open(_session, _image(1));
            break;
          case 'saveToDownloads':
            await artifacts.saveToDownloads(_session, _image(1));
            break;
        }
      }

      await expectLater(invoke(), throwsA(isA<PlatformException>()));
      native = null;
      await overwrite('new source');
      await invoke();
      expect(calls.last.bytes, utf8.encode('old image'));
    });
  }

  test('missing durable history never exports the current workspace image', () async {
    snapshots = ImageSnapshots(root: () async => support, maxBytes: 9);
    await files().materialize(_session, _image(1));
    await overwrite('new image');
    await files().materialize(_session, _image(2));
    await expectLater(files().open(_session, _image(1)), throwsA(isA<ImageSnapshotMissing>()));
    expect(calls, isEmpty);
  });

  test('live preview and non-image actions use the original file', () async {
    await files().open(_session, _image(1, snapshot: false));
    final document = Artifact(
      path: '/workspace/report.pdf',
      origin: ArtifactOrigin.linked,
      turn: 1,
      snapshotImage: true,
    );
    await files().saveToDownloads(_session, document);
    expect(calls.map((call) => call.path), [source.path, source.path]);
  });
}
