import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';

class AuthTokenStorage {
  AuthTokenStorage._();

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static Future<void> write(String token) async {
    await _secureStorage.write(key: ApiConstants.jwtTokenKey, value: token);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(ApiConstants.jwtTokenKey);
  }

  static Future<String?> read() async {
    final secureToken = await _secureStorage.read(
      key: ApiConstants.jwtTokenKey,
    );
    if (secureToken != null && secureToken.isNotEmpty) {
      return secureToken;
    }

    // Preserve existing sessions once, then remove the plaintext token.
    final prefs = await SharedPreferences.getInstance();
    final legacyToken = prefs.getString(ApiConstants.jwtTokenKey);
    if (legacyToken == null || legacyToken.isEmpty) {
      return null;
    }

    await write(legacyToken);
    return legacyToken;
  }

  static Future<void> clear() async {
    await _secureStorage.delete(key: ApiConstants.jwtTokenKey);
    await _secureStorage.delete(key: ApiConstants.refreshTokenKey);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(ApiConstants.jwtTokenKey);
  }

  // ── Refresh token (secure storage only; never mirrored to prefs) ──────────

  static Future<void> writeRefreshToken(String token) async {
    await _secureStorage.write(
      key: ApiConstants.refreshTokenKey,
      value: token,
    );
  }

  static Future<String?> readRefreshToken() async {
    return _secureStorage.read(key: ApiConstants.refreshTokenKey);
  }
}
