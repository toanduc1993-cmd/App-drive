import 'package:flutter/material.dart';

import '../config/app_config.dart';

/// Dải nhãn môi trường hiện ở MỌI màn khi KHÔNG phải production — để không nhầm
/// bản test với bản thật. Bản prod: không bọc gì, không tốn widget nào.
///
/// Dải CHIẾM CHỖ ở đáy (Column), KHÔNG chồng lên app. Bản overlay trước đây đè lên
/// nhãn bottom nav và tổng thanh toán ở màn xác nhận đơn — che chữ ở bất kỳ màn nào
/// có nội dung sát đáy. Chiếm chỗ thì không còn khái niệm "che" để mà đi dò từng màn.
///
/// Đổi lại: bản không-prod thấp hơn prod đúng bằng chiều cao dải (~14px) — giữ dải
/// mỏng để sai lệch layout dev/prod không đáng kể.
class EnvBadge extends StatelessWidget {
  const EnvBadge({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cfg = AppConfig.instance;
    if (cfg.isProd) return child; // prod → không hiện gì

    // Dải nuốt luôn phần safe-area dưới (vùng gesture bar) — vùng này app vốn không
    // dùng được, nên phần chiều cao THỰC SỰ lấy của app chỉ là chữ + padding.
    // removeBottom: nếu không bỏ, SafeArea trong từng màn vẫn chừa inset lần nữa → thừa 2 lần.
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Column(
      textDirection: TextDirection.ltr,
      children: [
        Expanded(
          child: MediaQuery.removePadding(context: context, removeBottom: true, child: child),
        ),
        Container(
          width: double.infinity,
          color: const Color(0xFF12233B),
          padding: EdgeInsets.only(left: 10, right: 10, top: 2, bottom: 2 + bottomInset),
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
      ],
    );
  }
}
