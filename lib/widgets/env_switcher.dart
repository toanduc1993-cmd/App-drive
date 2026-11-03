import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../providers/session_provider.dart';
import '../screens/login/login_screen.dart';
import '../services/sync_queue.dart';

/// Badge môi trường (LAB / STAGING / PROD). Ở debug/profile: chạm để đổi môi
/// trường — đổi host ⇒ dọn phiên (token khác host) rồi về màn đăng nhập.
/// Ở release: chỉ hiển thị nhãn, KHÔNG đổi được (chống lọt lab).
class EnvBadge extends ConsumerWidget {
  const EnvBadge({super.key, this.compact = false});

  /// compact = chip nhỏ (dùng trên AppBar/login); false = ListTile (trong Cài đặt).
  final bool compact;

  Color _color(Environment env) => switch (env) {
        Environment.dev => Colors.orange,
        Environment.staging => Colors.purple,
        Environment.prod => Colors.green,
      };

  Future<void> _switch(BuildContext context, WidgetRef ref) async {
    if (!AppConfig.instance.canSwitchEnvironment) return;
    final selected = await showModalBottomSheet<Environment>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Chọn môi trường', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final env in Environment.values)
              ListTile(
                leading: Icon(
                  env == AppConfig.instance.environment ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: _color(env),
                ),
                title: Text(_label(env)),
                subtitle: Text(_hostFor(env)),
                onTap: () => Navigator.of(context).pop(env),
              ),
          ],
        ),
      ),
    );
    if (selected == null || selected == AppConfig.instance.environment) return;
    // Gỡ mọi tài khoản TRƯỚC khi đổi host: huỷ phiên trên máy chủ cũ, token không dùng được ở môi trường mới.
    await ref.read(sessionProvider.notifier).logoutAll();
    await AppConfig.switchEnvironment(selected);
    // Hàng đợi thao tác theo môi trường (YCBS-01 §12.2): nạp hàng đợi của môi trường mới, không gửi nhầm.
    await SyncQueue.instance.reloadForEnvironment();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  static String _label(Environment env) => switch (env) {
        Environment.dev => 'LAB',
        Environment.staging => 'STAGING',
        Environment.prod => 'PROD',
      };

  static String _hostFor(Environment env) {
    // Chỉ để hiển thị trong bottom sheet — không ảnh hưởng logic.
    return switch (env) {
      Environment.dev => 'lab (dev)',
      Environment.staging => 'staging',
      Environment.prod => 'production',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = AppConfig.instance;
    final color = _color(cfg.environment);
    final canSwitch = cfg.canSwitchEnvironment;

    if (compact) {
      return InkWell(
        onTap: canSwitch ? () => _switch(context, ref) : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(cfg.environmentLabel, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
              if (canSwitch) Icon(Icons.arrow_drop_down, size: 16, color: color),
            ],
          ),
        ),
      );
    }

    return ListTile(
      leading: Icon(Icons.dns, color: color),
      title: const Text('Môi trường'),
      trailing: Text(cfg.environmentLabel, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
      onTap: canSwitch ? () => _switch(context, ref) : null,
      enabled: canSwitch,
    );
  }
}
