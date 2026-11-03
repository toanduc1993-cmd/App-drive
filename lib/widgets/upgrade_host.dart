import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_info.dart';
import '../services/sync_queue.dart';
import '../services/upgrade_gate.dart';
import '../theme/app_theme.dart';
import 'app_logo.dart';

/// Màn hình buộc cập nhật (YCBS-01 §12.3) phủ toàn app khi bản đang cài thấp hơn bản tối thiểu của máy chủ.
/// Thao tác chưa gửi vẫn giữ trên máy, tự gửi sau khi cập nhật.
class UpgradeHost extends StatelessWidget {
  const UpgradeHost({super.key, required this.child});
  final Widget child;

  static const _androidId = 'vn.xeca.khovan.driver';

  Future<void> _openStore() async {
    final uri = Platform.isAndroid
        ? Uri.parse('market://details?id=$_androidId')
        : Uri.parse('https://apps.apple.com/search?term=XECA');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && Platform.isAndroid) {
      await launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=$_androidId'), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: UpgradeGate.required,
      builder: (context, min, _) {
        if (min == null) return child;
        final pending = SyncQueue.instance.pendingCount;
        return Material(
          color: AppColors.bg,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AppLogo(size: 72)),
                  const SizedBox(height: 20),
                  Text('Cần cập nhật ứng dụng', textAlign: TextAlign.center, style: AppTheme.sora(size: 22, weight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  Text(
                    'Bản đang cài ${AppInfo.label.isEmpty ? '' : '(${AppInfo.label}) '}đã cũ. '
                    'Cập nhật lên bản $min trở lên để tiếp tục làm việc.',
                    textAlign: TextAlign.center,
                    style: AppTheme.manrope(size: 15),
                  ),
                  if (pending > 0) ...[
                    const SizedBox(height: 12),
                    Text('Còn $pending thao tác chưa gửi — vẫn giữ trên máy, tự gửi sau khi cập nhật.',
                        textAlign: TextAlign.center, style: AppTheme.manrope(size: 14, color: AppColors.secondary)),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(onPressed: _openStore, icon: const Icon(Icons.system_update), label: const Text('Cập nhật')),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
