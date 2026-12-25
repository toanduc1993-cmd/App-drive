import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/session_provider.dart';
import '../theme/app_theme.dart';

/// Màu + nhãn theo loại tài xế (SPEC app tài xế §4.6): XECA xanh, đối tác trung chuyển cam.
({String label, Color fg, Color bg}) driverTypeStyle(String type) =>
    switch (type) {
      'xeca' => (label: 'XECA', fg: AppColors.brand, bg: AppColors.tintBlue),
      '3pl' => (
        label: 'Đối tác',
        fg: const Color(0xFFC2570C),
        bg: AppColors.tintAmber,
      ),
      _ => (label: type, fg: AppColors.secondary, bg: AppColors.tintGrey),
    };

class DriverTypeTag extends StatelessWidget {
  const DriverTypeTag({super.key, required this.type});
  final String type;
  @override
  Widget build(BuildContext context) {
    final s = driverTypeStyle(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: s.bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        s.label,
        style: AppTheme.manrope(
          size: 11.5,
          weight: FontWeight.w800,
          color: s.fg,
        ),
      ),
    );
  }
}

/// Tài khoản đang dùng: username + nhãn loại tài xế. Đặt trên AppBar để luôn biết mình đang là ai — chỉ khi máy có từ hai tài khoản.
class AccountBadge extends ConsumerWidget {
  const AccountBadge({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    // Máy chỉ có một tài khoản (1.3.0+22): không hiện tên tài khoản — "Việc của tôi" chỉ còn biểu tượng tài khoản.
    if (me == null || session.accounts.length < 2) return const SizedBox.shrink();
    // Không chiếm quá nửa thanh tiêu đề: tiêu đề màn phải đọc đủ (rà đợt A, mục D); tên dài thì tên tài khoản rút gọn.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.45,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  me.username,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.manrope(
                    size: 13,
                    weight: FontWeight.w700,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
              // Màn hẹp (360 điểm), chữ phóng to: nhãn loại tài xế thu nhỏ lại, không tràn thanh tiêu đề.
              if (me.driverTypes.isNotEmpty)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final t in me.driverTypes) ...[
                        const SizedBox(width: 5),
                        DriverTypeTag(type: t),
                      ],
                    ]),
                  ),
                ),
              if (onTap != null)
                const Icon(
                  Icons.arrow_drop_down,
                  size: 20,
                  color: AppColors.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
