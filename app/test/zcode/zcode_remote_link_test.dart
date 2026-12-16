import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/ui/zcode/zcode_remote_link.dart';
import 'package:dsh_app/ui/zcode/zcode_remote_link_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('accepts only official HTTPS remote v3/v4 links on the default port', () {
    for (final value in [
      'https://zcode.z.ai/remote/v3',
      'https://zcode.z.ai/remote/v3/session?key=private',
      'https://zcode.chatglm.site/remote/v4/session#remote',
      'https://ZCODE.Z.AI:443/remote/v4',
    ]) {
      final result = ZCodeRemoteLink.validate(value);
      expect(result.status, ZCodeRemoteLinkStatus.valid, reason: value);
      expect(result.link?.raw, value);
    }
  });

  test('returns safe validation statuses for unsupported inputs', () {
    for (final (value, status) in <(String?, ZCodeRemoteLinkStatus)>[
      (null, ZCodeRemoteLinkStatus.empty),
      ('  ', ZCodeRemoteLinkStatus.empty),
      ('not a URL', ZCodeRemoteLinkStatus.malformed),
      ('http://zcode.z.ai/remote/v4', ZCodeRemoteLinkStatus.unsupportedScheme),
      ('https://user@zcode.z.ai/remote/v4', ZCodeRemoteLinkStatus.userInfo),
      ('https://@zcode.z.ai/remote/v4', ZCodeRemoteLinkStatus.userInfo),
      ('https://zcode.z.ai.evil/remote/v4', ZCodeRemoteLinkStatus.unsupportedHost),
      ('https://zcode.z.ai:443evil/remote/v4', ZCodeRemoteLinkStatus.unsupportedPort),
      ('https://zcode.z.ai:444/remote/v4', ZCodeRemoteLinkStatus.unsupportedPort),
      ('https://zcode.z.ai/remote/v5', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4evil', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/../settings', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/%2e%2e/settings', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/%2e./settings', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/%2fadmin', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/%5cadmin', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/%25%32%66admin', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/remote/v4/a%00b', ZCodeRemoteLinkStatus.unsupportedPath),
      ('https://zcode.z.ai/ordinary-page', ZCodeRemoteLinkStatus.unsupportedPath),
    ]) {
      expect(ZCodeRemoteLink.validate(value).status, status, reason: '$value');
    }
  });

  test('navigation stays on the selected official host and remote path', () {
    final link = ZCodeRemoteLink.validate('https://zcode.z.ai/remote/v4?key=private').link!;
    expect(link.allowsNavigation('https://zcode.z.ai/remote/v4/sessions'), isTrue);
    expect(link.allowsNavigation('https://zcode.z.ai/remote/v3/'), isTrue);
    for (final value in [
      'http://zcode.z.ai/remote/v4',
      'https://zcode.chatglm.site/remote/v4',
      'https://evil.example/remote/v4',
      'https://user@zcode.z.ai/remote/v4',
      'https://zcode.z.ai:8443/remote/v4',
      'https://zcode.z.ai/settings',
      'file:///data/private',
      'javascript:alert(1)',
    ]) {
      expect(link.allowsNavigation(value), isFalse, reason: value);
    }
  });

  test('secure store persists only validated links and removes invalid saved values', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final storage = FlutterSecureStorage();
    final store = ZCodeRemoteLinkStore(AppSecureStorage(storage));
    final link = ZCodeRemoteLink.validate('https://zcode.z.ai/remote/v4?key=secret').link!;

    await store.write(link);
    expect(await storage.read(key: ZCodeRemoteLinkStore.storageKey), link.raw);
    expect((await store.read())?.raw, link.raw);
    await storage.write(key: ZCodeRemoteLinkStore.storageKey, value: 'https://evil.example/remote/v4');
    expect(await store.read(), isNull);
    expect(await storage.read(key: ZCodeRemoteLinkStore.storageKey), isNull);
    expect(await storage.readAll(), isEmpty);
    await store.write(link);
    await store.clear();
    expect(await store.read(), isNull);
    expect(await storage.readAll(), isEmpty);
  });
}
