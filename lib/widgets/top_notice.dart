import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Một dòng báo ở ĐẦU màn hình (1.1.2+10): thay thanh báo ở đáy màn hình, vốn đè lên nút xác nhận và ô nhập.
class TopNoticeData {
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color color;
  const TopNoticeData(this.text, {this.actionLabel, this.onAction, this.color = AppColors.ink});
}

/// Màn nhập đang mở cho đơn nào — để không hiện nhắc việc của đơn KHÁC khi tài xế đang nhập (giữ lại, hiện khi rời màn nhập).
abstract final class FormFocus {
  static final ValueNotifier<String?> requestId = ValueNotifier<String?>(null);
  static final List<String> _open = [];

  /// Màn nhập mở / đóng (có thể chồng hai màn của cùng một đơn: "Nhận hàng" → "Báo thiếu hàng cho kho").
  static void enter(String id) {
    _open.add(id);
    requestId.value = id;
  }

  static void leave(String id) {
    _open.remove(id);
    requestId.value = _open.isEmpty ? null : _open.last;
  }
}

abstract final class TopNotice {
  static final ValueNotifier<TopNoticeData?> current = ValueNotifier<TopNoticeData?>(null);
  static Timer? _timer;

  static void show(String text,
      {String? actionLabel, VoidCallback? onAction, Color color = AppColors.ink, Duration duration = const Duration(seconds: 6)}) {
    _timer?.cancel();
    current.value = TopNoticeData(text, actionLabel: actionLabel, onAction: onAction, color: color);
    _timer = Timer(duration, hide);
  }

  static void hide() {
    _timer?.cancel();
    _timer = null;
    current.value = null;
  }
}

/// Bọc cả ứng dụng: vẽ dòng báo đè lên phần đầu màn hình (trên thanh tiêu đề), không chiếm chỗ của nút ở đáy.
class TopNoticeHost extends StatelessWidget {
  const TopNoticeHost({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      child,
      ValueListenableBuilder<TopNoticeData?>(
        valueListenable: TopNotice.current,
        builder: (context, n, _) {
          if (n == null) return const SizedBox.shrink();
          return Positioned(
            top: 0, left: 0, right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Material(
                  key: const Key('top-notice'),
                  color: n.color,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                    child: Row(children: [
                      Expanded(
                        child: Text(n.text, maxLines: 3, overflow: TextOverflow.ellipsis,
                            style: AppTheme.manrope(size: 14, weight: FontWeight.w600, color: Colors.white)),
                      ),
                      if (n.actionLabel != null)
                        TextButton(
                          onPressed: () {
                            final f = n.onAction;
                            TopNotice.hide();
                            f?.call();
                          },
                          child: Text(n.actionLabel!, style: AppTheme.manrope(size: 14, weight: FontWeight.w800, color: Colors.white)),
                        ),
                      const IconButton(
                        icon: Icon(Icons.close, color: Colors.white, size: 20),
                        onPressed: TopNotice.hide,
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ]);
  }
}
