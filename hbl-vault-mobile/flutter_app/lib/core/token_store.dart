// lib/core/token_store.dart
// Secure token storage using flutter_secure_storage.
// Never logs token values.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'constants.dart';

class TokenStore {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<void> storeTokens(String access, String refresh) async {
    await _storage.write(key: AppConstants.keyAccessToken, value: access);
    await _storage.write(key: AppConstants.keyRefreshToken, value: refresh);
  }

  static Future<String?> getAccessToken() =>
      _storage.read(key: AppConstants.keyAccessToken);

  static Future<String?> getRefreshToken() =>
      _storage.read(key: AppConstants.keyRefreshToken);

  static Future<void> storeUser(String userJson) =>
      _storage.write(key: AppConstants.keyUser, value: userJson);

  static Future<String?> getUser() =>
      _storage.read(key: AppConstants.keyUser);

  static Future<void> storeDeviceId(String deviceId) =>
      _storage.write(key: AppConstants.keyDeviceId, value: deviceId);

  static Future<String?> getDeviceId() =>
      _storage.read(key: AppConstants.keyDeviceId);

  static const String _keyServerUrl = 'hbl_custom_server_url';

  static Future<void> storeServerUrl(String url) =>
      _storage.write(key: _keyServerUrl, value: url);

  static Future<String?> getServerUrl() =>
      _storage.read(key: _keyServerUrl);

  static Future<void> clearAll() => _storage.deleteAll();
}
