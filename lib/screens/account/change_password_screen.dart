import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import '../home/home_shell.dart';

/// ACC-03 — Đổi mật khẩu. [forced] = bắt buộc đổi lần đầu (không cho quay lại).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key, this.forced = false});
  final bool forced;

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_new.text.length < 6) {
      setState(() => _error = 'Mật khẩu mới phải từ 6 ký tự');
      return;
    }
    if (_new.text != _confirm.text) {
      setState(() => _error = 'Xác nhận mật khẩu không khớp');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(memberApiProvider).changePassword(_old.text, _new.text);
      await ref.read(sessionProvider.notifier).refreshProfile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã đổi mật khẩu')));
      if (widget.forced) {
        Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const HomeShell()), (r) => false);
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.forced,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6F9),
        body: Column(
          children: [
            if (!widget.forced)
              const SubHeader(title: 'Đổi mật khẩu')
            else
              Container(
                decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFEEF1F5)))),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Text('Đổi mật khẩu lần đầu', style: AppTheme.sora(size: 20, weight: FontWeight.w800)),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (widget.forced)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('Vui lòng đổi mật khẩu do BTNET cấp trước khi tiếp tục.', style: AppTheme.manrope(size: 15, color: AppColors.secondary, height: 1.4)),
                    ),
                  AppCard(
                    child: Column(
                      children: [
                        _field(_old, 'Mật khẩu hiện tại'),
                        const SizedBox(height: 14),
                        _field(_new, 'Mật khẩu mới'),
                        const SizedBox(height: 14),
                        _field(_confirm, 'Xác nhận mật khẩu mới'),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: AppTheme.manrope(size: 13, color: AppColors.red)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Xác nhận'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.manrope(size: 14, weight: FontWeight.w600, color: AppColors.inkSoft)),
        const SizedBox(height: 6),
        TextField(controller: c, obscureText: true, style: AppTheme.manrope(size: 16), decoration: const InputDecoration(hintText: '••••••')),
      ],
    );
  }
}
