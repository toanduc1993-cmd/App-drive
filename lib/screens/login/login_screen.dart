import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../providers/session_provider.dart';
import '../../services/app_info.dart';
import '../../theme/app_theme.dart';
import '../../widgets/account_badge.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/env_switcher.dart';
import '../jobs/jobs_screen.dart';

/// Đăng nhập bằng tài khoản XECA cấp cho tài xế (role có kv_driver).
/// [addAccount]: thêm tài khoản khi đã có tài khoản khác (có nút quay lại, SPEC §4.6).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.initialUsername, this.addAccount = false});
  final String? initialUsername;
  final bool addAccount;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final _username = TextEditingController(text: widget.initialUsername ?? '');
  final _password = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(sessionProvider.notifier).reloadAccounts());
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final u = _username.text.trim();
    final p = _password.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Vui lòng nhập tên đăng nhập và mật khẩu');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(u, p);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const JobsScreen()), (r) => false);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = AppConfig.instance.multiAccountEnabled && !widget.addAccount
        ? ref.watch(sessionProvider).accounts.where((a) => a.hasSession).toList()
        : const [];
    return Scaffold(
      appBar: widget.addAccount ? AppBar(title: const Text('Thêm tài khoản')) : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              const Align(alignment: Alignment.centerRight, child: EnvBadge(compact: true)),
              const SizedBox(height: 28),
              const Center(child: AppLogo(size: 84)),
              const SizedBox(height: 16),
              Center(child: Text('XECA Tài xế', style: AppTheme.sora(size: 26, weight: FontWeight.w800))),
              Center(
                child: Text('Giao nhận BTCOM · Kho trung chuyển · Bưu điện',
                    style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
              ),
              const SizedBox(height: 32),
              Text('Tên đăng nhập', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: _username,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(hintText: 'vd: taixe.sn01', prefixIcon: Icon(Icons.person_outline)),
              ),
              const SizedBox(height: 16),
              Text('Mật khẩu', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: _password,
                obscureText: _obscure,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!, style: AppTheme.manrope(size: 14, color: AppColors.red)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _submit,
                child: _loading
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Đăng nhập'),
              ),
              if (saved.isNotEmpty) ...[
                const SizedBox(height: 28),
                Text('Hoặc dùng tài khoản đã lưu', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
                for (final a in saved)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Row(children: [
                      Flexible(child: Text(a.username, overflow: TextOverflow.ellipsis)),
                      for (final t in a.driverTypes) ...[const SizedBox(width: 6), DriverTypeTag(type: t)],
                    ]),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => switchAccountAndGo(context, ref, a.username),
                  ),
              ],
              const SizedBox(height: 24),
              if (AppInfo.label.isNotEmpty)
                Center(child: Text('Phiên bản ${AppInfo.label}', style: AppTheme.manrope(size: 12, color: AppColors.muted))),
            ],
          ),
        ),
      ),
    );
  }
}
