import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../config/app_config.dart';

/// Hồ sơ 1 tài khoản đã lưu trên máy (SPEC app tài xế §4.6). KHÔNG chứa mật khẩu.
class SavedAccount {
  final String username;
  final String name;
  /// 'xeca' / '3pl' — như `Me.driverTypes`.
  final List<String> driverTypes;
  /// Còn token (false = cần đăng nhập lại).
  final bool hasSession;

  const SavedAccount({required this.username, required this.name, this.driverTypes = const [], this.hasSession = false});

  SavedAccount withSession(bool v) => SavedAccount(username: username, name: name, driverTypes: driverTypes, hasSession: v);

  Map<String, dynamic> toJson() => {'username': username, 'name': name, 'driver_types': driverTypes};

  factory SavedAccount.fromJson(Map j) => SavedAccount(
        username: '${j['username'] ?? ''}',
        name: '${j['name'] ?? j['username'] ?? ''}',
        driverTypes: (j['driver_types'] as List? ?? const []).map((e) => '$e').toList(),
      );
}

class AccountTokens {
  final String token;
  final String refreshToken;
  final int exp;
  const AccountTokens({required this.token, required this.refreshToken, required this.exp});
}

/// Lưu token theo TỪNG tài khoản (Keychain iOS / EncryptedSharedPreferences Android).
///
/// - `accounts_v1`: danh sách hồ sơ (thứ tự thêm vào);
/// - `active_account`: username đang dùng;
/// - `tok:<username>`: `{token, refreshToken, exp}` của tài khoản đó.
///
/// Mọi hàm ghi token nhận tên tài khoản tường minh → làm mới token luôn ghi đúng chủ sở hữu.
class TokenStorage {
  static const int maxAccounts = 5;
  // Theo môi trường (AppConfig.ns): tài khoản LAB và production không dùng chung token.
  static String get _accountsKey => AppConfig.instance.ns('accounts_v1');
  static String get _activeKey => AppConfig.instance.ns('active_account');
  static String get _tokPrefix => AppConfig.instance.ns('tok:');
  // Khoá của bản 1 tài khoản trước đây.
  static const List<String> _legacyKeys = ['access_token', 'refresh_token', 'token_exp'];

  static const FlutterSecureStorage _secure = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static String normalize(String username) => username.trim().toLowerCase();

  // ---- Hồ sơ tài khoản ----

  static Future<List<SavedAccount>> accounts() async {
    final raw = await _secure.read(key: _accountsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = (jsonDecode(raw) as List).whereType<Map>().map(SavedAccount.fromJson).toList();
    return [for (final a in list) a.withSession(await tokensOf(a.username) != null)];
  }

  static Future<void> _writeAccounts(List<SavedAccount> list) =>
      _secure.write(key: _accountsKey, value: jsonEncode(list.map((a) => a.toJson()).toList()));

  /// Thêm mới (cuối danh sách) hoặc cập nhật hồ sơ, giữ nguyên vị trí.
  static Future<void> upsertAccount(SavedAccount a) async {
    final list = await accounts();
    final i = list.indexWhere((x) => x.username == a.username);
    if (i >= 0) {
      list[i] = a;
    } else {
      list.add(a);
    }
    await _writeAccounts(list);
  }

  /// Gỡ hẳn tài khoản khỏi máy (hồ sơ + token). Gỡ tài khoản đang dùng → không còn tài khoản active.
  static Future<void> removeAccount(String username) async {
    final list = await accounts()
      ..removeWhere((x) => x.username == username);
    await _writeAccounts(list);
    await clearTokens(username);
    if (await activeUsername() == username) await setActive(null);
  }

  static Future<String?> activeUsername() => _secure.read(key: _activeKey);

  static Future<void> setActive(String? username) =>
      username == null ? _secure.delete(key: _activeKey) : _secure.write(key: _activeKey, value: username);

  // ---- Token ----

  static Future<void> saveTokens({
    required String account,
    required String token,
    required String refreshToken,
    required int exp,
  }) =>
      _secure.write(key: '$_tokPrefix$account', value: jsonEncode({'token': token, 'refreshToken': refreshToken, 'exp': exp}));

  static Future<AccountTokens?> tokensOf(String account) async {
    final raw = await _secure.read(key: '$_tokPrefix$account');
    if (raw == null || raw.isEmpty) return null;
    final j = jsonDecode(raw) as Map;
    final token = '${j['token'] ?? ''}';
    if (token.isEmpty) return null;
    return AccountTokens(token: token, refreshToken: '${j['refreshToken'] ?? ''}', exp: (j['exp'] as num?)?.toInt() ?? 0);
  }

  /// Chuyển token sang tên khác (tên gõ lúc đăng nhập khác tên chuẩn server trả về).
  static Future<void> moveTokens(String from, String to) async {
    if (from == to) return;
    final raw = await _secure.read(key: '$_tokPrefix$from');
    if (raw != null) await _secure.write(key: '$_tokPrefix$to', value: raw);
    await _secure.delete(key: '$_tokPrefix$from');
  }

  static Future<bool> isTokenExpired(String account) async {
    final t = await tokensOf(account);
    if (t == null) return true;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= (t.exp - 60);
  }

  /// Xoá token nhưng GIỮ hồ sơ → tài khoản hiện "cần đăng nhập lại".
  static Future<void> clearTokens(String account) => _secure.delete(key: '$_tokPrefix$account');

  /// Xoá mọi tài khoản + token (đổi môi trường, đăng xuất tất cả).
  static Future<void> clearAll() async {
    for (final a in await accounts()) {
      await clearTokens(a.username);
    }
    await _secure.delete(key: _accountsKey);
    await setActive(null);
  }

  /// Dọn khoá của bản 1 tài khoản cũ (chưa phát hành) — người dùng đăng nhập lại 1 lần.
  static Future<void> clearLegacy() async {
    for (final k in _legacyKeys) {
      await _secure.delete(key: k);
    }
  }
}
