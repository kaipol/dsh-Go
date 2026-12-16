import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

void main() {
  group('file mentions (dsh-file-reference grammar)', () {
    test('plain, quoted, folders', () {
      expect(formatFileMention('lib/main.dart'), '@lib/main.dart');
      expect(formatFileMention('lib/ui', directory: true), '@lib/ui/');
      expect(formatFileMention('lib/my file.dart'), '@"lib/my file.dart"');
      // A quoted folder keeps its quote open, as the official completion writes it.
      expect(formatFileMention('my dir', directory: true), '@"my dir/');
      expect(formatFileMention('lib', directory: true, preserveQuote: true), '@"lib/');
      expect(formatFileMention('a"b'), isNull);
      expect(formatFileMention('a\u0007b'), isNull);
    });
  });

  group('session mentions (dsh-session-reference URI)', () {
    test('matches what a 0.2.1-rc.2 Host returned', () {
      // `sessionReferenceResolver/candidates` on a throwaway `dsh web`.
      const id = 'session-82738f84-e2e3-4f58-aa10-83114d56ab4a';
      expect(
        formatSessionMention(id, '修复 登录] 问题'),
        r'@[修复 登录\] 问题](dsh-session:InNlc3Npb24tODI3MzhmODQtZTJlMy00ZjU4LWFhMTAtODMxMTRkNTZhYjRhIg)',
      );
      expect(
        decodeSessionReferenceUri('dsh-session:InNlc3Npb24tODI3MzhmODQtZTJlMy00ZjU4LWFhMTAtODMxMTRkNTZhYjRhIg'),
        id,
      );
      expect(decodeSessionReferenceUri('dsh-session:InNlc3Npb24'), isNull);
      expect(decodeSessionReferenceUri('dsh-session:not*base64'), isNull);
    });

    test('pattern and label escapes', () {
      final m = sessionMentionPattern.firstMatch(r'看 @[a\]b\\c](dsh-session:ImEi) 吧')!;
      expect(unescapeMentionLabel(m[1]!), r'a]b\c');
      expect(m[2], 'dsh-session:ImEi');
    });
  });

  group('wire calls', () {
    test('fileReferences/list and sessionReferenceResolver/candidates', () async {
      final carrier = _Carrier({
        'fileReferences/list': (_) => [
          {'path': 'lib', 'kind': 'directory'},
          {'path': 'lib/main.dart', 'kind': 'file'},
          {'path': '', 'kind': 'file'},
        ],
        'sessionReferenceResolver/candidates': (_) => [
          {
            'sessionId': 's1',
            'label': 'child',
            'displayTitle': '检查依赖',
            'sameWorkspace': true,
            'createdAt': 1792821424113,
            'mention': '@[检查依赖](dsh-session:InMxIg)',
          },
          {'sessionId': 's2', 'label': 'no mention'},
        ],
      });
      final client = DshClient.withCarrier(carrier);
      final files = await client.fileReferences('main', 'li');
      expect(carrier.calls.last.$1, 'fileReferences/list');
      expect(carrier.calls.last.$2, {'agentId': 'main', 'query': 'li'});
      expect(
        [for (final f in files) (f.path, f.isDirectory, f.name, f.parent)],
        [('lib', true, 'lib', ''), ('lib/main.dart', false, 'main.dart', 'lib')],
      );
      expect(files.first.mention, '@lib/');
      final sessions = await client.sessionReferences('main', '');
      expect(carrier.calls.last.$1, 'sessionReferenceResolver/candidates');
      expect(carrier.calls.last.$2, {'agentId': 'main', 'query': ''});
      expect(sessions, hasLength(1));
      expect(sessions.single.title, '检查依赖');
      expect(sessions.single.createdAt, DateTime.fromMillisecondsSinceEpoch(1792821424113));
    });
  });
}

class _Carrier extends DshCarrier {
  _Carrier(this.handlers);
  final Map<String, Object? Function(Map<String, Object?>)> handlers;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  String get kind => 'test';

  @override
  DshTracer? get tracer => null;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    calls.add((endpoint, args));
    final handler = handlers[endpoint];
    if (handler == null) throw DshHttpException(404, 'endpoint $endpoint is not served by this Host');
    return RpcOk(handler(args));
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) => Future.error(const DshTransportException('no mux'));

  @override
  Future<void> close() async {}
}
