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

  String _key(String sourceId) => 'mymedia.source.$sourceId.token';

  Future<void> saveToken(String sourceId, String token) {
    return _storage.write(key: _key(sourceId), value: token);
  }

  Future<String?> readToken(String sourceId) {
    return _storage.read(key: _key(sourceId));
  }

  Future<void> deleteToken(String sourceId) {
    return _storage.delete(key: _key(sourceId));
  }
}
