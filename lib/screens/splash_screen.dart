import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/session_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_logo.dart';
import 'jobs/jobs_screen.dart';
import 'login/login_screen.dart';

/// Màn khởi động: kiểm token → lấy hồ sơ → vào "Việc của tôi" hoặc đăng nhập.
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
    final ok = ref.read(sessionProvider).status == SessionStatus.authenticated;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ok ? const JobsScreen() : const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const AppLogo(size: 88),
            const SizedBox(height: 18),
            Text('XECA Tài xế', style: AppTheme.sora(size: 22, weight: FontWeight.w800)),
            const SizedBox(height: 28),
            const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
      ),
    );
  }
}
