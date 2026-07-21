import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_info.dart';
import '../services/version_gate.dart';
import '../theme/app_theme.dart';
import '../widgets/bt_logo.dart';

/// Màn CHẶN CỨNG khi phiên bản đang dùng đã ngừng hỗ trợ (bản pilot cũ).
/// Không cho thoát (PopScope canPop: false) — chỉ còn đường cập nhật.
class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key, required this.check});
  final VersionCheck check;

  /// "0.1.0 (1)" nếu đọc được version, ngược lại rơi về build number.
  String get _currentLabel => AppInfo.label.isEmpty ? 'build ${check.currentBuild}' : AppInfo.label;

  Future<void> _openUpdate(BuildContext context) async {
    final url = check.updateUrl.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có link cập nhật — liên hệ nhân viên phụ trách.')),
      );
      return;
    }
    final uri = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không mở được link: $url')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final msg = check.message.trim().isEmpty
        ? 'Phiên bản bạn đang dùng đã ngừng hỗ trợ. Vui lòng cập nhật để tiếp tục sử dụng.'
        : check.message;
    return PopScope(
      canPop: false, // chặn nút back — bắt buộc cập nhật
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6F9),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BtLogo(size: 76),
                  const SizedBox(height: 24),
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(26)),
                    child: const Icon(Icons.system_update_rounded, size: 44, color: AppColors.amber),
                  ),
                  const SizedBox(height: 22),
                  Text('Cần cập nhật ứng dụng',
                      textAlign: TextAlign.center,
                      style: AppTheme.sora(size: 21, weight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  Text(msg,
                      textAlign: TextAlign.center,
                      style: AppTheme.manrope(size: 15, color: AppColors.secondary, height: 1.5)),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      check.latestVersion.isNotEmpty
                          ? 'Bản đang dùng: $_currentLabel  ·  Bản mới: ${check.latestVersion}'
                          : 'Bản đang dùng: $_currentLabel  ·  Yêu cầu tối thiểu: build ${check.minBuild}',
                      textAlign: TextAlign.center,
                      style: AppTheme.manrope(size: 13, color: AppColors.muted),
                    ),
                  ),
                  const SizedBox(height: 26),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _openUpdate(context),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Cập nhật ngay'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Nếu cần hỗ trợ, liên hệ nhân viên phụ trách của bạn.',
                      textAlign: TextAlign.center,
                      style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
