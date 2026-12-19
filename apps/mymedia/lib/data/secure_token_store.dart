import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureTokenStore {
  SecureTokenStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          (Platform.isMacOS
              // The legacy Keychain does not need a provisioning profile or
              // keychain-access-groups entitlement for a local-only app.
              ? const FlutterSecureStorage(
                  mOptions: MacOsOptions(usesDataProtectionKeychain: false),
                )
              : const FlutterSecureStorage());

  final FlutterSecureStorage _storage;

  static const _tmdbTokenKey = 'mymedia.tmdb.token';

  String _key(String sourceId) => 'mymedia.source.$sourceId.secret';

  Future<void> saveSecret(String sourceId, String secret) {
    return _storage.write(key: _key(sourceId), value: secret);
  }

  Future<String?> readSecret(String sourceId) {
    return _storage.read(key: _key(sourceId));
  }

  Future<void> deleteSecret(String sourceId) {
    return _storage.delete(key: _key(sourceId));
  }

  Future<void> saveTmdbToken(String token) {
    return _storage.write(key: _tmdbTokenKey, value: token);
  }

  Future<String?> readTmdbToken() {
    return _storage.read(key: _tmdbTokenKey);
  }

  Future<void> deleteTmdbToken() {
    return _storage.delete(key: _tmdbTokenKey);
  }
}
