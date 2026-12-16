import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The Android plugin uses one error code for all exceptions and sends the
/// Java stack in details. A locked store or an I/O error can still recover.
bool credentialsUnreadable(Object? error) {
  if (error is! PlatformException) return false;
  if (const {'secrets_unreadable', 'secrets_key_missing', 'secrets_key_unusable'}.contains(error.code)) return true;
  final details = error.details;
  return error.code == 'Exception encountered' && details is String && _unreadableCause.hasMatch(details);
}

final _unreadableCause = RegExp(
  r'^(?:Caused by: )?(?:android\.security\.keystore\.KeyPermanentlyInvalidatedException|'
  r'javax\.crypto\.(?:AEADBadTagException|BadPaddingException))(?::|$)',
  multiLine: true,
);

class AppSecureStorage {
  const AppSecureStorage([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<String?> read({required String key}) => _storage.read(key: key);

  Future<void> write({required String key, required String? value}) => _storage.write(key: key, value: value);

  Future<void> delete({required String key}) => _storage.delete(key: key);

  Future<Map<String, String>> readAll() => _storage.readAll();
}
