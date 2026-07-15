import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/session_provider.dart';
import '../../services/biometric_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/bt_logo.dart';
import '../home/home_shell.dart';
import 'login_screen.dart';

/// ACC-05 — Mở khóa phiên bằng sinh trắc học trước khi vào app.
class BiometricLockScreen extends ConsumerStatefulWidget {
  const BiometricLockScreen({super.key});

  @override
  ConsumerState<BiometricLockScreen> createState() => _BiometricLockScreenState();
}

class _BiometricLockScreenState extends ConsumerState<BiometricLockScreen> {
  final _bio = BiometricService();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _auth());
  }

  Future<void> _auth() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await _bio.authenticate(reason: 'Xác thực để vào BTNET Member');
    if (!mounted) return;
    setState(() => _busy = false);
    if (r == BiometricResult.success) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomeShell()));
    } else if (r == BiometricResult.unavailable) {
      _toLogin();
    }
  }

  Future<void> _toLogin() async {
    await ref.read(sessionProvider.notifier).logout();
    if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const BtLogo(size: 80),
            const SizedBox(height: 24),
            const Icon(Icons.fingerprint_rounded, size: 64, color: AppColors.brand),
            const SizedBox(height: 12),
            Text('Xác thực để tiếp tục', style: AppTheme.sora(size: 18, weight: FontWeight.w800)),
            const SizedBox(height: 24),
            FilledButton(onPressed: _busy ? null : _auth, child: const Text('Mở khóa')),
            TextButton(onPressed: _toLogin, child: Text('Đăng nhập lại', style: AppTheme.manrope(color: AppColors.secondary))),
          ],
        ),
      ),
    );
  }
}
