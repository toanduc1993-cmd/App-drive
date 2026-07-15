import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lưu token an toàn (Keychain iOS / EncryptedSharedPreferences Android). ACC-05.
class TokenStorage {
  static const String _tokenKey = 'access_token';
  static const String _refreshTokenKey = 'refresh_token';
  static const String _tokenExpKey = 'token_exp';
  static const String _biometricEnabledKey = 'biometric_enabled';

  static const FlutterSecureStorage _secure = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static Future<void> saveTokens({
    required String token,
    required String refreshToken,
    required int exp,
  }) async {
    await _secure.write(key: _tokenKey, value: token);
    await _secure.write(key: _refreshTokenKey, value: refreshToken);
    await _secure.write(key: _tokenExpKey, value: exp.toString());
  }

  static Future<String?> getToken() => _secure.read(key: _tokenKey);
  static Future<String?> getRefreshToken() => _secure.read(key: _refreshTokenKey);

  static Future<int?> getTokenExp() async {
    final raw = await _secure.read(key: _tokenExpKey);
    if (raw == null) return null;
    return int.tryParse(raw);
  }

  static Future<bool> isTokenExpired() async {
    final exp = await getTokenExp();
    if (exp == null) return true;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= (exp - 60);
  }

  static Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  static Future<void> clearTokens() async {
    await _secure.delete(key: _tokenKey);
    await _secure.delete(key: _refreshTokenKey);
    await _secure.delete(key: _tokenExpKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_biometricEnabledKey);
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_biometricEnabledKey, enabled);
  }

  static Future<bool> isBiometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_biometricEnabledKey) ?? false;
  }
}
