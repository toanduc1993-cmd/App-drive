import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Bàn phím trên cả ứng dụng (1.3.0+22):
///   - chạm ra ngoài ô đang gõ, hoặc kéo màn, thì ẩn bàn phím (bàn phím không che nút chính);
///   - trên iPhone, ô số (mã 6 số, ô số lượng) có thanh "Xong" phía trên bàn phím — bàn phím số của iPhone không có nút ẩn.
///     Thanh chiếm chỗ như bàn phím (màn co lại) nên ô đang gõ vẫn nhìn thấy.
class KeyboardHost extends StatefulWidget {
  const KeyboardHost({super.key, required this.child});
  final Widget child;

  /// Chiều cao thanh "Xong".
  static const doneBarHeight = 44.0;

  @override
  State<KeyboardHost> createState() => _KeyboardHostState();
}

class _KeyboardHostState extends State<KeyboardHost> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  /// Ô chữ đang gõ (null = không có).
  static EditableText? _editing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    if (ctx.widget is EditableText) return ctx.widget as EditableText;
    return ctx.findAncestorWidgetOfExactType<EditableText>();
  }

  void _onPointerDown(PointerDownEvent e) {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (focus == null || ctx == null || _editing() == null) return;
    // Cả khung ô chữ (kể cả phần viền, nhãn), không chỉ phần chữ — chạm vào viền ô không làm bàn phím nháy.
    RenderObject? box;
    ctx.visitAncestorElements((el) {
      if (el.widget is TextField) {
        box = el.findRenderObject();
        return false;
      }
      return true;
    });
    box ??= ctx.findRenderObject();
    final b = box;
    if (b is! RenderBox || !b.hasSize || !b.attached) return;
    final rect = b.localToGlobal(Offset.zero) & b.size;
    if (!rect.contains(e.position)) focus.unfocus();
  }

  bool _onScroll(ScrollUpdateNotification n) {
    // Chỉ khi tài xế kéo màn (không phải màn tự cuộn tới ô đang gõ).
    if (n.dragDetails != null && _editing() != null) FocusManager.instance.primaryFocus?.unfocus();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final editing = _editing();
    final numeric = editing != null && editing.keyboardType.index == TextInputType.number.index;
    final showDone = numeric && defaultTargetPlatform == TargetPlatform.iOS && mq.viewInsets.bottom > 0;
    Widget child = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      child: NotificationListener<ScrollUpdateNotification>(onNotification: _onScroll, child: widget.child),
    );
    // Giữ nguyên cấu trúc cây khi thanh "Xong" hiện / ẩn (không làm mất trạng thái các màn).
    return Stack(
      children: [
        MediaQuery(
          data: showDone ? mq.copyWith(viewInsets: mq.viewInsets.copyWith(bottom: mq.viewInsets.bottom + KeyboardHost.doneBarHeight)) : mq,
          child: child,
        ),
        if (showDone)
          Positioned(
            left: 0,
            right: 0,
            bottom: mq.viewInsets.bottom,
            height: KeyboardHost.doneBarHeight,
            child: Material(
              key: const Key('keyboard-done-bar'),
              color: const Color(0xFFF1F2F4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const Key('keyboard-done'),
                    onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
                    child: Text(
                      'Xong',
                      style: AppTheme.manrope(size: 17, weight: FontWeight.w800, color: AppColors.brand),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
