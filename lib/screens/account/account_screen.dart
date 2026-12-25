import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../providers/session_provider.dart';
import '../../services/app_info.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/env_switcher.dart';
import '../../widgets/ui_kit.dart';
import '../jobs/jobs_screen.dart';
import '../login/login_screen.dart';

/// Đăng xuất khi còn thao tác chưa gửi: chặn, chỉ cho làm tiếp khi người dùng xác nhận chấp nhận mất dữ liệu
/// (YCBS-01 §12.2). Trả true nếu được đăng xuất.
Future<bool> confirmLoseQueue(BuildContext context, int pending) async {
  if (pending == 0) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Còn thao tác chưa gửi'),
      content: Text('Còn $pending thao tác chưa gửi lên máy chủ. Đăng xuất bây giờ sẽ MẤT các thao tác này (kể cả ảnh).\n\n'
          'Nên bật mạng và chờ đồng bộ xong rồi mới đăng xuất.'),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Ở lại, chờ đồng bộ')),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.red),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Vẫn đăng xuất, chấp nhận mất'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Tài khoản: tên, username, phiên bản, môi trường, đăng xuất (SPEC app tài xế §4.5).
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    final multi = AppConfig.instance.multiAccountEnabled;
    return Scaffold(
      appBar: AppBar(title: const Text('Tài khoản')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(me?.name ?? '—', style: AppTheme.sora(size: 18)),
            Text(me?.username ?? '', style: AppTheme.manrope(color: AppColors.secondary)),
            if ((me?.driverTypeLabel ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(me!.driverTypeLabel, style: AppTheme.manrope(size: 14, weight: FontWeight.w700, color: AppColors.brand)),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            ListTile(title: const Text('Phiên bản'), trailing: Text(AppInfo.label)),
            // Bản chính thức không hiện địa chỉ máy chủ (1.3.0+22); bản thử vẫn hiện để biết đang nối đâu.
            if (!AppConfig.instance.isProd) ListTile(title: const Text('Máy chủ'), trailing: Text(AppConfig.instance.apiHost)),
            const EnvBadge(),
          ]),
        ),
        if (multi) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.swap_horiz),
            label: Text(session.others.isEmpty ? 'Thêm tài khoản' : 'Chuyển tài khoản (${session.accounts.length})'),
            onPressed: () => showAccountSwitcher(context, ref),
          ),
        ],
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          label: Text(multi && session.others.isNotEmpty ? 'Đăng xuất ${me?.username ?? ''}' : 'Đăng xuất'),
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
          onPressed: () async {
            final pending = SyncQueue.instance.pendingFor(TokenStorage.normalize(me?.username ?? '')).length;
            if (!await confirmLoseQueue(context, pending)) return;
            final stillIn = await ref.read(sessionProvider.notifier).logout();
            if (!context.mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => stillIn ? const JobsScreen() : const LoginScreen()), (r) => false);
          },
        ),
        if (multi && session.others.isNotEmpty) ...[
          const SizedBox(height: 12),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
            onPressed: () async {
              await ref.read(sessionProvider.notifier).logoutAll();
              if (!context.mounted) return;
              Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (r) => false);
            },
            child: const Text('Đăng xuất tất cả tài khoản'),
          ),
        ],
      ]),
    );
  }
}
