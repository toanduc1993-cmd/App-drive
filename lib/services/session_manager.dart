import 'package:flutter/material.dart';

import '../screens/login/login_screen.dart';
import 'token_storage.dart';

/// Điều phối phiên đăng nhập cấp app: dọn token + đưa về [LoginScreen] khi BE
/// từ chối refresh token dứt khoát. Gọi được từ ngoài cây widget nhờ navigatorKey.
abstract final class SessionManager {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Để màn chi tiết biết lúc người dùng quay lại màn (1.1.2+10: tự tải lại).
  static final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();

  static bool _forcingLogout = false;

  static void markLoggedIn() => _forcingLogout = false;

  /// Phiên của tài khoản đang dùng hết hạn: xoá token (giữ hồ sơ → "cần đăng nhập lại") rồi về
  /// đăng nhập, điền sẵn tên tài khoản. Tài khoản khác đã lưu không bị ảnh hưởng.
  static Future<void> forceLogout({String? reason}) async {
    if (_forcingLogout) return;
    _forcingLogout = true;
    final active = await TokenStorage.activeUsername();
    if (active != null) await TokenStorage.clearTokens(active);
    _goToLogin(active);
    messengerKey.currentState
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(
        backgroundColor: Colors.red.shade700,
        duration: const Duration(seconds: 5),
        content: Text(reason ?? 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.'),
      ));
  }

  static void _goToLogin(String? username) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen(initialUsername: username)),
      (route) => false,
    );
  }
}
