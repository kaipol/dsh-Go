import '../../secrets/secure_storage.dart';
import 'zcode_remote_link.dart';

/// The saved remote URL contains a desktop session link; it never belongs in
/// ordinary preferences or diagnostics.
class ZCodeRemoteLinkStore {
  ZCodeRemoteLinkStore([AppSecureStorage? storage]) : _storage = storage ?? const AppSecureStorage();

  static const storageKey = 'zcode.remote.link.v1';
  final AppSecureStorage _storage;

  Future<ZCodeRemoteLink?> read() async {
    final raw = await _storage.read(key: storageKey);
    final result = ZCodeRemoteLink.validate(raw);
    if (!result.isValid) {
      if (raw != null) await clear();
      return null;
    }
    return result.link;
  }

  Future<void> write(ZCodeRemoteLink link) => _storage.write(key: storageKey, value: link.raw);

  Future<void> clear() => _storage.delete(key: storageKey);
}
