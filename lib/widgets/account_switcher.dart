import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/session_provider.dart';
import '../screens/jobs/job_detail_screen.dart';
import '../screens/jobs/jobs_screen.dart';
import '../screens/login/login_screen.dart';
import '../services/sync_queue.dart';
import '../services/token_storage.dart';
import '../theme/app_theme.dart';
import 'account_badge.dart';

/// Chuyển sang [username] rồi về "Việc của tôi" (mở tiếp [openRequestId] nếu có).
/// Tài khoản cần đăng nhập lại → mở màn đăng nhập điền sẵn tên.
Future<void> switchAccountAndGo(BuildContext context, WidgetRef ref, String username, {String? openRequestId}) async {
  final nav = Navigator.of(context);
  final ok = await ref.read(sessionProvider.notifier).switchTo(username);
  if (!ok) {
    await nav.push(MaterialPageRoute(builder: (_) => LoginScreen(initialUsername: username, addAccount: true)));
    return;
  }
  nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const JobsScreen()), (r) => false);
  if (openRequestId != null) nav.push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: openRequestId, autoOpen: true)));
}

/// Danh sách tài khoản đã lưu (SPEC app tài xế §4.6).
Future<void> showAccountSwitcher(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _AccountSheet(parent: context),
  );
}

class _AccountSheet extends ConsumerWidget {
  const _AccountSheet({required this.parent});
  final BuildContext parent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final active = TokenStorage.normalize(session.me?.username ?? '');
    final full = session.accounts.length >= TokenStorage.maxAccounts;
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text('Tài khoản trên máy này', style: AppTheme.sora(size: 16)),
        ),
        for (final a in session.accounts)
          ListTile(
            leading: Icon(a.username == active ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: a.username == active ? AppColors.brand : AppColors.muted),
            title: Row(children: [
              Flexible(child: Text(a.name, overflow: TextOverflow.ellipsis)),
              for (final t in a.driverTypes) ...[const SizedBox(width: 6), DriverTypeTag(type: t)],
            ]),
            subtitle: Text(a.hasSession ? a.username : '${a.username} · cần đăng nhập lại',
                style: AppTheme.manrope(size: 13, color: a.hasSession ? AppColors.secondary : AppColors.red)),
            trailing: IconButton(
              tooltip: 'Gỡ tài khoản',
              icon: const Icon(Icons.close, color: AppColors.muted),
              onPressed: () => _remove(context, ref, a),
            ),
            onTap: a.username == active
                ? () => Navigator.pop(context)
                : () {
                    Navigator.pop(context);
                    switchAccountAndGo(parent, ref, a.username);
                  },
          ),
        const Divider(),
        ListTile(
          enabled: !full,
          leading: const Icon(Icons.person_add_alt_1_outlined),
          title: const Text('Thêm tài khoản'),
          subtitle: full ? const Text('Tối đa ${TokenStorage.maxAccounts} tài khoản — gỡ bớt trước khi thêm') : null,
          onTap: () {
            Navigator.pop(context);
            Navigator.of(parent).push(MaterialPageRoute(builder: (_) => const LoginScreen(addAccount: true)));
          },
        ),
        const SizedBox(height: 8),
      ]),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, SavedAccount a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Gỡ tài khoản'),
        content: Text('Gỡ ${a.username} khỏi máy này? Lần sau phải đăng nhập lại bằng mật khẩu.'
            '${SyncQueue.instance.pendingFor(a.username).isEmpty ? '' : '\n\nCÒN ${SyncQueue.instance.pendingFor(a.username).length} THAO TÁC CHƯA ĐỒNG BỘ — gỡ sẽ mất các thao tác này.'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Gỡ')),
        ],
      ),
    );
    if (ok != true) return;
    final wasActive = TokenStorage.normalize(ref.read(sessionProvider).me?.username ?? '') == a.username;
    final stillIn = await ref.read(sessionProvider.notifier).removeAccount(a.username);
    if (!wasActive || !parent.mounted) return;
    if (context.mounted) Navigator.pop(context);
    Navigator.of(parent).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => stillIn ? const JobsScreen() : const LoginScreen()),
      (r) => false,
    );
  }
}
