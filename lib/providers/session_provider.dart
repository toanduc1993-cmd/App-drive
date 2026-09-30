import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/offline_store.dart';
import '../services/push_service.dart';
import '../services/sync_queue.dart';
import '../services/session_manager.dart';
import '../services/token_storage.dart';
import 'providers.dart';

enum SessionStatus { unknown, authenticated, unauthenticated }

class SessionState {
  final SessionStatus status;
  final Me? me;
  /// Tài khoản đã lưu trên máy (SPEC app tài xế §4.6).
  final List<SavedAccount> accounts;
  const SessionState(this.status, {this.me, this.accounts = const []});

  /// Tài khoản khác tài khoản đang dùng.
  List<SavedAccount> get others =>
      accounts.where((a) => a.username != TokenStorage.normalize(me?.username ?? '')).toList();
}

/// Mã lỗi nghĩa là phiên của tài khoản không còn dùng được (khác lỗi mạng).
const _authErrors = {'NO_REFRESH_TOKEN', 'REFRESH_REJECTED', 'UNAUTHENTICATED'};

Me _meOf(SavedAccount a) => Me(username: a.username, name: a.name, isDriver: true, driverTypes: a.driverTypes);

SavedAccount _profileOf(Me me) =>
    SavedAccount(username: TokenStorage.normalize(me.username), name: me.name, driverTypes: me.driverTypes, hasSession: true);

/// Phiên đăng nhập + hồ sơ người dùng (kv.request.me), hỗ trợ nhiều tài khoản trên 1 máy.
class SessionController extends StateNotifier<SessionState> {
  SessionController(this._ref) : super(const SessionState(SessionStatus.unknown));
  final Ref _ref;

  bool get _multi => AppConfig.instance.multiAccountEnabled;

  Future<void> _publish(Me? me) async {
    final accounts = await TokenStorage.accounts();
    if (!mounted) return;
    state = SessionState(me == null ? SessionStatus.unauthenticated : SessionStatus.authenticated,
        me: me, accounts: accounts);
  }

  Future<void> bootstrap() async {
    await TokenStorage.clearLegacy();
    final active = await TokenStorage.activeUsername();
    final saved = (await TokenStorage.accounts()).where((a) => a.username == active).firstOrNull;
    if (active == null || saved == null || !saved.hasSession) {
      await _publish(null);
      return;
    }
    try {
      final me = await _ref.read(xecaApiProvider).me();
      await TokenStorage.upsertAccount(_profileOf(me));
      SessionManager.markLoggedIn();
      await _publish(me);
    } on ApiException catch (e) {
      if (_authErrors.contains(e.code)) {
        await TokenStorage.clearTokens(active);
        await _publish(null);
        return;
      }
      // Lỗi mạng/máy chủ: vẫn vào app bằng hồ sơ đã lưu; danh sách việc sẽ báo lỗi và cho thử lại.
      debugPrint('bootstrap: dùng hồ sơ đã lưu của $active (${e.code})');
      SessionManager.markLoggedIn();
      await _publish(_meOf(saved));
    }
  }

  /// Đọc lại danh sách tài khoản (vd sau khi phiên bị buộc đăng xuất ngoài Riverpod).
  Future<void> reloadAccounts() async {
    final active = await TokenStorage.activeUsername();
    final saved = (await TokenStorage.accounts()).where((a) => a.username == active).firstOrNull;
    await _publish(saved != null && saved.hasSession ? (state.me ?? _meOf(saved)) : null);
  }

  /// Đăng nhập (thêm tài khoản). Tắt nhiều tài khoản → gỡ các tài khoản khác.
  Future<void> login(String username, String password) async {
    final key = TokenStorage.normalize(username);
    final existing = await TokenStorage.accounts();
    if (_multi && existing.length >= TokenStorage.maxAccounts && !existing.any((a) => a.username == key)) {
      throw ApiException('TOO_MANY_ACCOUNTS', 'Tối đa ${TokenStorage.maxAccounts} tài khoản — gỡ bớt trước khi thêm');
    }
    final tokens = await ApiClient.login(username: username, password: password);
    await TokenStorage.saveTokens(
      account: key,
      token: (tokens['token'] ?? '').toString(),
      refreshToken: (tokens['refreshToken'] ?? '').toString(),
      exp: (tokens['exp'] as num?)?.toInt() ?? 0,
    );
    final Me me;
    try {
      me = await _ref.read(xecaApiProvider).me(as: key);
    } catch (e) {
      await TokenStorage.clearTokens(key);
      rethrow;
    }
    if (!me.isDriver) {
      await ApiClient.logout(key);
      await TokenStorage.clearTokens(key);
      throw ApiException('NOT_DRIVER',
          'Tài khoản chưa được cấp vai trò tài xế ("XECA - Tài xế XECA" hoặc "XECA - Tài xế Sao Nghệ")');
    }
    final profile = _profileOf(me);
    await TokenStorage.moveTokens(key, profile.username);
    if (!_multi) {
      for (final other in existing.where((a) => a.username != profile.username)) {
        await PushService.instance.unregister(other.username);
        await ApiClient.logout(other.username);
        await TokenStorage.removeAccount(other.username);
      }
    }
    await TokenStorage.upsertAccount(profile);
    await _activate(profile.username, me);
  }

  Future<void> _activate(String username, Me me) async {
    await TokenStorage.setActive(username);
    ApiClient.bumpGeneration();
    SessionManager.markLoggedIn();
    await _publish(me);
  }

  /// Chuyển sang tài khoản đã lưu. false = tài khoản cần đăng nhập lại (UI mở màn đăng nhập).
  Future<bool> switchTo(String username) async {
    final saved = (await TokenStorage.accounts()).where((a) => a.username == username).firstOrNull;
    if (saved == null || !saved.hasSession) {
      await _publish(state.me); // đọc lại danh sách → hiện "cần đăng nhập lại"
      return false;
    }
    await _activate(username, _meOf(saved));
    unawaited(_refreshProfile(username));
    return true;
  }

  /// Cập nhật tên / loại tài xế của tài khoản (role có thể vừa đổi trên web).
  Future<void> _refreshProfile(String username) async {
    try {
      final me = await _ref.read(xecaApiProvider).me(as: username);
      await TokenStorage.upsertAccount(_profileOf(me));
      if (!mounted) return;
      if (TokenStorage.normalize(state.me?.username ?? '') == username) await _publish(me);
    } on ApiException catch (e) {
      debugPrint('Không cập nhật được hồ sơ $username: ${e.code}');
      if (mounted) await _publish(state.me);
    }
  }

  /// Gỡ 1 tài khoản (huỷ phiên trên server). Trả true nếu vẫn còn tài khoản đang dùng.
  Future<bool> removeAccount(String username) async {
    final wasActive = TokenStorage.normalize(state.me?.username ?? '') == username;
    await PushService.instance.unregister(username); // cần phiên còn sống → trước khi huỷ phiên
    await ApiClient.logout(username);
    await TokenStorage.removeAccount(username);
    await SyncQueue.instance.dropAccount(username);
    await OfflineStore.clearAccount(username);
    if (!wasActive) {
      await _publish(state.me);
      return true;
    }
    ApiClient.bumpGeneration();
    for (final a in await TokenStorage.accounts()) {
      if (a.hasSession && await switchTo(a.username)) return true;
    }
    await _publish(null);
    return false;
  }

  /// "Đăng xuất" = gỡ tài khoản đang dùng.
  Future<bool> logout() async {
    final u = await TokenStorage.activeUsername();
    if (u == null) {
      await _publish(null);
      return false;
    }
    return removeAccount(u);
  }

  /// Gỡ mọi tài khoản (đăng xuất tất cả, đổi môi trường).
  Future<void> logoutAll() async {
    for (final a in await TokenStorage.accounts()) {
      await PushService.instance.unregister(a.username);
      await ApiClient.logout(a.username);
    }
    await TokenStorage.clearAll();
    ApiClient.bumpGeneration();
    await _publish(null);
  }
}

final sessionProvider = StateNotifierProvider<SessionController, SessionState>((ref) => SessionController(ref));

/// Username của tài khoản đang dùng. Provider dữ liệu `watch` cái này để tự tải lại khi chuyển tài khoản.
final activeAccountProvider = Provider<String?>((ref) => ref.watch(sessionProvider.select((s) => s.me?.username)));
