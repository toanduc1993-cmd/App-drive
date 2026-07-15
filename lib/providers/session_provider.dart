import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/member_profile.dart';
import '../services/api_client.dart';
import '../services/member_api.dart';
import '../services/session_manager.dart';
import '../services/token_storage.dart';
import 'cart_provider.dart';
import 'providers.dart';

enum SessionStatus { unknown, authenticated, unauthenticated }

class SessionState {
  final SessionStatus status;
  final MemberProfile? profile;
  const SessionState(this.status, {this.profile});
}

/// Phiên đăng nhập + hồ sơ member (global state — Q7 Riverpod).
class SessionController extends StateNotifier<SessionState> {
  SessionController(this._ref) : super(const SessionState(SessionStatus.unknown));
  final Ref _ref;

  MemberApi get _api => _ref.read(memberApiProvider);

  /// Khởi động app: có token → lấy profile → authenticated; ngược lại unauthenticated.
  Future<void> bootstrap() async {
    if (!await TokenStorage.isLoggedIn()) {
      state = const SessionState(SessionStatus.unauthenticated);
      return;
    }
    try {
      final profile = await _api.profile();
      SessionManager.markLoggedIn();
      state = SessionState(SessionStatus.authenticated, profile: profile);
    } on ApiException {
      await TokenStorage.clearTokens();
      state = const SessionState(SessionStatus.unauthenticated);
    }
  }

  /// Đăng nhập bằng SĐT + mật khẩu (ACC-01).
  Future<void> login(String username, String password) async {
    final tokens = await ApiClient.login(username: username, password: password);
    await TokenStorage.saveTokens(
      token: (tokens['token'] ?? '').toString(),
      refreshToken: (tokens['refreshToken'] ?? '').toString(),
      exp: (tokens['exp'] as num?)?.toInt() ?? 0,
    );
    final profile = await _api.profile();
    SessionManager.markLoggedIn();
    state = SessionState(SessionStatus.authenticated, profile: profile);
  }

  Future<void> refreshProfile() async {
    final profile = await _api.profile();
    state = SessionState(SessionStatus.authenticated, profile: profile);
  }

  Future<void> logout() async {
    await _ref.read(cartProvider.notifier).clearAll(); // giỏ không lộ sang tài khoản khác
    await TokenStorage.clearTokens();
    state = const SessionState(SessionStatus.unauthenticated);
  }
}

final sessionProvider = StateNotifierProvider<SessionController, SessionState>(
  (ref) => SessionController(ref),
);
