import 'dart:async';

import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/state/provider_keys.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('default and injected stores share existing Android keys and null writes delete', () async {
    const app = AppSecureStorage();
    const injected = AppSecureStorage(FlutterSecureStorage());
    const original = FlutterSecureStorage();
    await original.write(key: 'existing', value: 'first');
    expect(await app.read(key: 'existing'), 'first');
    await app.write(key: '新', value: 'line one\nline two');
    expect(await injected.readAll(), {'existing': 'first', '新': 'line one\nline two'});
    await injected.delete(key: 'existing');
    await app.write(key: '新', value: null);
    expect(await original.readAll(), isEmpty);
  });

  test('retained secret stores keep their Android keys and namespaces', () async {
    final remote = SecureSecretStore();
    const provider = SecureProviderKeyVault();
    await remote.write('password', 'ssh');
    await provider.write('custom', 'provider');
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ready = Completer<void>();
    container.listen(settingsProvider, (_, next) {
      if (next.loaded && !ready.isCompleted) ready.complete();
    }, fireImmediately: true);
    await ready.future;
    await container.read(settingsProvider.notifier).setApiKey('  deepseek  ');
    expect(await const FlutterSecureStorage().readAll(), {
      'remote.password': 'ssh',
      'provider_key_custom': 'provider',
      'deepseek_api_key': 'deepseek',
    });
    expect(await remote.read('password'), 'ssh');
    expect(await provider.readAll(), {'custom': 'provider'});
    await remote.delete('password');
    expect(await remote.read('password'), isNull);
    expect(await provider.readAll(), {'custom': 'provider'});
  });

  test('only permanent storage failures indicate unreadable credentials', () {
    PlatformException androidError(String details) =>
        PlatformException(code: 'Exception encountered', details: details);
    for (final cause in [
      'android.security.keystore.KeyPermanentlyInvalidatedException',
      'javax.crypto.AEADBadTagException: verification failed',
      'java.security.InvalidKeyException: unwrap failed\nCaused by: javax.crypto.BadPaddingException: bad padding',
    ]) {
      expect(credentialsUnreadable(androidError(cause)), isTrue);
    }
    expect(credentialsUnreadable(androidError('android.security.keystore.UserNotAuthenticatedException')), isFalse);
    expect(credentialsUnreadable(androidError('java.io.IOException: storage unavailable')), isFalse);
    expect(credentialsUnreadable(PlatformException(code: 'secrets_unreadable')), isTrue);
    expect(credentialsUnreadable(PlatformException(code: 'secrets_io')), isFalse);
    expect(credentialsUnreadable(null), isFalse);
  });
}
