import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/app_info.dart';
import '../../services/version_gate.dart';
import '../../theme/app_theme.dart';
import '../../widgets/bt_logo.dart';
import '../account/change_password_screen.dart';
import '../force_update_screen.dart';
import '../home/home_shell.dart';

/// Đăng nhập bằng SĐT + mật khẩu (ACC-01) — style theo prototype (gradient + card nổi).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final phone = _phone.text.trim();
    final pass = _password.text;
    if (phone.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Vui lòng nhập số điện thoại và mật khẩu');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(phone, pass);
      if (!mounted) return;
      // Đăng nhập trên bản đã ngừng hỗ trợ → chặn ngay, không cho vào app.
      final version = await VersionGate(ref.read(memberApiProvider)).check();
      if (!mounted) return;
      if (version.blocked) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => ForceUpdateScreen(check: version)),
          (route) => false,
        );
        return;
      }
      final mustChange = ref.read(sessionProvider).profile?.mustChangePassword == true;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => mustChange ? const ChangePasswordScreen(forced: true) : const HomeShell()),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFEAF3FD), Color(0xFFDCEBFB), Color(0xFFD2E4FA)],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 48),
                const BtLogo(size: 84),
                const SizedBox(height: 16),
                Text('BTNET Member', style: AppTheme.sora(size: 26, weight: FontWeight.w800)),
                Text('Đặt hàng cho thành viên', style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
                const SizedBox(height: 28),
                // Card đăng nhập nổi
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 22),
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: const [BoxShadow(color: Color(0x24122850), blurRadius: 42, offset: Offset(0, 16))],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Đăng nhập', style: AppTheme.sora(size: 22, weight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                        'Nhập số điện thoại và mật khẩu do BTNET cấp để bắt đầu đặt hàng.',
                        style: AppTheme.manrope(size: 15, color: AppColors.secondary, height: 1.5),
                      ),
                      const SizedBox(height: 24),
                      _label('Số điện thoại'),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        style: AppTheme.manrope(size: 17, weight: FontWeight.w600),
                        decoration: const InputDecoration(
                          hintText: '0912 345 678',
                          prefixIcon: Icon(Icons.phone_outlined, color: AppColors.muted),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _label('Mật khẩu'),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _password,
                        obscureText: _obscure,
                        style: AppTheme.manrope(size: 17, weight: FontWeight.w600),
                        decoration: InputDecoration(
                          hintText: 'Mật khẩu',
                          prefixIcon: const Icon(Icons.lock_outline, color: AppColors.muted),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                color: AppColors.muted),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.error_outline, size: 18, color: AppColors.red),
                            const SizedBox(width: 6),
                            Expanded(child: Text(_error!, style: AppTheme.manrope(size: 13, color: AppColors.red))),
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _loading ? null : _submit,
                        child: _loading
                            ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('Đăng nhập'),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Chưa có tài khoản? Liên hệ nhân viên kinh doanh BTNET để được cấp quyền.',
                        textAlign: TextAlign.center,
                        style: AppTheme.manrope(size: 13, color: AppColors.muted, height: 1.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  AppInfo.label.isEmpty
                      ? 'Dành cho thành viên'
                      : 'Phiên bản ${AppInfo.label} · Dành cho thành viên',
                  textAlign: TextAlign.center,
                  style: AppTheme.manrope(size: 13, color: AppColors.muted),
                ),
                // Bản không phải prod: nói rõ đang nối backend nào, tránh test nhầm môi trường.
                if (!AppConfig.instance.isProd) ...[
                  const SizedBox(height: 4),
                  Text(
                    AppConfig.instance.environmentBadge,
                    textAlign: TextAlign.center,
                    style: AppTheme.manrope(size: 12, weight: FontWeight.w700, color: AppColors.amber),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(String t) => Text(t, style: AppTheme.manrope(size: 15, weight: FontWeight.w600, color: AppColors.inkSoft));
}
