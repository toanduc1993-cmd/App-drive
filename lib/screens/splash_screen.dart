import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/session_provider.dart';
import '../services/token_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/bt_logo.dart';
import 'home/home_shell.dart';
import 'login/biometric_lock_screen.dart';
import 'login/login_screen.dart';

/// Màn khởi động: bootstrap phiên (kiểm token → lấy profile) rồi điều hướng.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    await ref.read(sessionProvider.notifier).bootstrap();
    if (!mounted) return;
    final status = ref.read(sessionProvider).status;
    if (status != SessionStatus.authenticated) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }
    // ACC-05 — nếu bật mở khóa sinh trắc học → yêu cầu xác thực trước khi vào app.
    final useBiometric = await TokenStorage.isBiometricEnabled();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => useBiometric ? const BiometricLockScreen() : const HomeShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const BtLogo(size: 88),
            const SizedBox(height: 18),
            Text('BTNET Member', style: AppTheme.sora(size: 22, weight: FontWeight.w800)),
            const SizedBox(height: 28),
            const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
      ),
    );
  }
}
