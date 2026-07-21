import 'package:flutter/material.dart';

import '../config/app_config.dart';

/// Dải nhãn môi trường hiện ở MỌI màn khi KHÔNG phải production — để không nhầm
/// bản test với bản thật. Bản prod: không bọc gì, không tốn widget nào.
///
/// Đặt ở đáy màn hình (ít che nội dung hơn đỉnh) và [IgnorePointer] nên không chặn thao tác.
class EnvBadge extends StatelessWidget {
  const EnvBadge({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cfg = AppConfig.instance;
    if (cfg.isProd) return child; // prod → không hiện gì

    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: SafeArea(
              top: false,
              child: Align(
                // Góc trái đáy: che ít nhất thanh điều hướng dưới (đã IgnorePointer nên không chặn bấm).
                alignment: Alignment.bottomLeft,
                child: Container(
                  margin: const EdgeInsets.only(left: 6, bottom: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xCC12233B),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    cfg.environmentBadge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontSize: 9.5,
                      height: 1.2,
                      color: Color(0xFFFFD166),
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
