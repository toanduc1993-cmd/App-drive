import 'package:flutter/material.dart';

import '../screens/login/login_screen.dart';
import 'token_storage.dart';

/// Điều phối phiên đăng nhập cấp app: dọn token + đưa về [LoginScreen] khi BE
/// từ chối refresh token dứt khoát. Gọi được từ ngoài cây widget nhờ navigatorKey.
abstract final class SessionManager {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  static bool _forcingLogout = false;

  static void markLoggedIn() => _forcingLogout = false;

  static Future<void> forceLogout({String? reason}) async {
    if (_forcingLogout) return;
    _forcingLogout = true;
    await TokenStorage.clearTokens();
    _goToLogin();
    messengerKey.currentState
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(
        backgroundColor: Colors.red.shade700,
        duration: const Duration(seconds: 5),
        content: Text(reason ?? 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.'),
      ));
  }

  static void _goToLogin() {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }
}
