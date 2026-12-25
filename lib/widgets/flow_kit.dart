import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../models/server_errors.dart';
import '../services/net_monitor.dart';
import '../theme/app_theme.dart';

/// Đợt B — các mảnh giao diện dùng chung cho màn việc (bản phác `_xem-thu/giao-dien-dot-B`).
/// Chữ phụ tối thiểu 15, vùng chạm tối thiểu 44 (nút chính cao 56).

const double kMinTouch = 44;
const double kMainButtonHeight = 56;

/// Nhãn loại chuyến "Về kho Sao Nghệ" (xanh) / "Đi bưu điện" (xanh lá).
class KindTag extends StatelessWidget {
  const KindTag({super.key, required this.text, required this.post});
  final String text;
  final bool post;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: post ? AppColors.tintGreen : AppColors.tintBlue, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: AppTheme.manrope(size: 15, weight: FontWeight.w800, color: post ? const Color(0xFF0F6B47) : AppColors.brand)),
      );
}

/// Khối trắng bo tròn của màn việc.
class FlowCard extends StatelessWidget {
  const FlowCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.border, this.color});
  final Widget child;
  final EdgeInsets padding;
  final Color? border;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: border == null ? null : Border.all(color: border!, width: 2),
        ),
        child: child,
      );
}

/// Tiêu đề mục đánh số: "1. Hàng có đủ không?".
class StepTitle extends StatelessWidget {
  const StepTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(text, style: AppTheme.sora(size: 17, weight: FontWeight.w800)),
      );
}

/// Ô chọn lớn có biểu tượng: "Đủ hàng, đúng số" / "Thiếu hàng". Không chọn sẵn hộ tài xế.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({super.key, required this.title, this.subtitle, required this.icon, required this.iconColor, required this.selected,
      required this.onTap, this.error = false});
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color iconColor;
  final bool selected;
  final bool error;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final borderColor = error ? AppColors.red : (selected ? AppColors.green : AppColors.inputBorder);
    return Material(
      color: selected ? AppColors.tintGreen : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: selected || error ? 2 : 1.2),
          ),
          child: Row(children: [
            Icon(icon, size: 32, color: iconColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: AppTheme.sora(size: 18, weight: FontWeight.w800)),
                if (subtitle != null) Text(subtitle!, style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Lý do chọn bằng nút (bản phác 06, 13, 17). Gửi lên máy chủ vẫn là một chuỗi lý do.
class ReasonChips extends StatelessWidget {
  const ReasonChips({super.key, required this.options, required this.value, required this.onChanged, this.error = false});
  final List<String> options;
  final String? value;
  final bool error;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final o in options)
            ChoicePill(text: o, selected: o == value, error: error, onTap: () => onChanged(o), key: Key('reason-$o')),
        ],
      );
}

class ChoicePill extends StatelessWidget {
  const ChoicePill({super.key, required this.text, required this.selected, required this.onTap, this.error = false});
  final String text;
  final bool selected;
  final bool error;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: selected ? AppColors.tintBlue : Colors.white,
        borderRadius: BorderRadius.circular(28),
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                  color: selected ? AppColors.brand : (error ? AppColors.red : AppColors.inputBorder), width: selected || error ? 2 : 1.2),
            ),
            child: Text(text,
                style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: selected ? AppColors.brand : AppColors.ink)),
          ),
        ),
      );
}

/// Ô chụp ảnh: chưa có → khung nét đứt "Chụp ảnh hàng"; đã có → "Đã chụp N ảnh · Chụp lại".
class PhotoSlot extends StatelessWidget {
  const PhotoSlot({super.key, required this.label, required this.count, required this.onTake, this.doneLabel, this.error = false,
      this.uploading = false});
  final String label;
  final String? doneLabel;
  final int count;
  final bool error;
  final bool uploading;
  final VoidCallback onTake;
  @override
  Widget build(BuildContext context) {
    if (count > 0) {
      return Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.only(left: 16, right: 4),
        decoration: BoxDecoration(color: AppColors.tintGreen, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          const Icon(Icons.check, color: AppColors.green, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(doneLabel ?? 'Đã chụp $count ảnh', style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
              if (uploading) Text('Đang gửi ảnh ở nền — bạn vẫn bấm xác nhận được', style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
            ]),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(kMinTouch * 2, kMinTouch)),
            onPressed: onTake,
            child: Text('Chụp thêm', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.brand)),
          ),
        ]),
      );
    }
    return CustomPaint(
      painter: _DashedBorder(color: error ? AppColors.red : AppColors.muted, solid: error),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTake,
          child: SizedBox(
            height: 72,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.photo_camera_outlined, color: error ? AppColors.red : AppColors.ink),
              const SizedBox(width: 10),
              Text(label, style: AppTheme.manrope(size: 17, weight: FontWeight.w800, color: error ? AppColors.red : AppColors.ink)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color, this.solid = false});
  final Color color;
  final bool solid;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = solid ? 2 : 1.4;
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16));
    final path = Path()..addRRect(rrect);
    if (solid) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color || old.solid != solid;
}

/// Mã 6 số in to trong 6 ô (màn bàn giao tại bến của tài xế XECA).
class CodeBoxes extends StatelessWidget {
  const CodeBoxes({super.key, required this.code, this.length = 6});
  final String code;
  final int length;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (var i = 0; i < length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: AspectRatio(
                aspectRatio: 0.8,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.inputBorder, width: 1.4),
                  ),
                  child: Text(i < code.length ? code[i] : '', style: AppTheme.sora(size: 30, weight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        ],
      );
}

/// Ô gõ mã 6 số: 6 ô vuông, một ô nhập ẩn phía sau (bàn phím số).
class CodeInput extends StatefulWidget {
  const CodeInput({super.key, required this.onChanged, this.error = false, this.length = 6});
  final ValueChanged<String> onChanged;
  final bool error;
  final int length;
  @override
  State<CodeInput> createState() => _CodeInputState();
}

class _CodeInputState extends State<CodeInput> {
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = _ctl.text;
    return GestureDetector(
      onTap: () => _focus.requestFocus(),
      child: Stack(children: [
        Row(children: [
          for (var i = 0; i < widget.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: AspectRatio(
                aspectRatio: 0.85,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: widget.error ? AppColors.red : (i == code.length && _focus.hasFocus ? AppColors.brand : AppColors.inputBorder),
                      width: widget.error || (i == code.length && _focus.hasFocus) ? 2 : 1.4,
                    ),
                  ),
                  child: Text(i < code.length ? code[i] : '', style: AppTheme.sora(size: 28, weight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        ]),
        // Ô nhập thật: trong suốt, phủ lên 6 ô.
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              key: const Key('code-input'),
              controller: _ctl,
              focusNode: _focus,
              keyboardType: TextInputType.number,
              maxLength: widget.length,
              showCursor: false,
              enableInteractiveSelection: false,
              decoration: const InputDecoration(counterText: '', border: InputBorder.none),
              onChanged: (v) {
                final digits = v.replaceAll(RegExp(r'\D'), '');
                if (digits != v) _ctl.text = digits;
                setState(() {});
                widget.onChanged(digits);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

/// Nút viền nhỏ: "Chỉ đường", "Gọi thủ kho".
class SmallAction extends StatelessWidget {
  const SmallAction({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(kMinTouch, 52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          side: const BorderSide(color: AppColors.inputBorder, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          foregroundColor: AppColors.ink,
        ),
        icon: Icon(icon, size: 22, color: AppColors.brand),
        label: Text(label, style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
        onPressed: onTap,
      );
}

/// Mở ứng dụng bản đồ theo tên + địa chỉ (đợt B không dùng toạ độ).
Future<void> openDirections(String name, [String? address]) async {
  final q = Uri.encodeComponent([name, if ((address ?? '').trim().isNotEmpty) address!.trim()].join(', '));
  await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$q'), mode: LaunchMode.externalApplication);
}

Future<void> callPhone(String phone) => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), '')));

/// Khối "Lấy hàng ở / Giao cho": nhãn nhỏ, tên đậm, dòng phụ, nút chỉ đường và nút gọi (thiếu số thì không có nút gọi).
class PlaceBlock extends StatelessWidget {
  const PlaceBlock({super.key, required this.label, required this.name, this.sub, this.directions, this.callLabel, this.phone});
  final String label;
  final String name;
  final String? sub;
  final VoidCallback? directions;
  final String? callLabel;
  final String? phone;
  @override
  Widget build(BuildContext context) => FlowCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: AppColors.secondary)),
          const SizedBox(height: 2),
          Text(name, style: AppTheme.sora(size: 19, weight: FontWeight.w800)),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(sub!, style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
          ],
          if (directions != null || (phone ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 10, children: [
              if (directions != null) SmallAction(icon: Icons.place_outlined, label: 'Chỉ đường', onTap: directions!),
              if ((phone ?? '').isNotEmpty) SmallAction(icon: Icons.call_outlined, label: callLabel ?? 'Gọi', onTap: () => callPhone(phone!)),
            ]),
          ],
        ]),
      );
}

/// Dải "Đang mất mạng" ở đầu màn việc.
class OfflineStrip extends StatelessWidget {
  const OfflineStrip({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: NetMonitor.instance,
        builder: (context, _) => NetMonitor.instance.isOnline
            ? const SizedBox.shrink()
            : Container(
                key: const Key('offline-strip'),
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Icon(Icons.warning_amber_rounded, color: AppColors.amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Đang mất mạng. Bạn cứ làm tiếp, ứng dụng tự gửi khi có mạng.',
                        style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ]),
              ),
      );
}

/// Thanh đáy của màn việc: dòng trạng thái ("Còn 2 việc ở trên" trung tính trước khi bấm; "Còn thiếu…" đỏ sau khi bấm),
/// nút chính cố định cùng chỗ, cùng màu; nút phụ / lối rẽ (chữ đỏ) tuỳ màn.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.label, required this.onPressed, this.status, this.missing, this.busy = false,
      this.danger = false, this.secondary, this.onSecondary, this.link, this.onLink, this.onMissingTap, this.footnote});
  final String label;
  final VoidCallback? onPressed;
  /// Chữ trung tính trên nút.
  final String? status;
  /// Sau khi bấm mà còn thiếu: khung đỏ nhạt trên nút.
  final String? missing;
  final VoidCallback? onMissingTap;
  final bool busy;
  final bool danger;
  final String? secondary;
  final VoidCallback? onSecondary;
  final String? link;
  final VoidCallback? onLink;
  final String? footnote;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Container(
          color: AppColors.bg,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (link != null)
              TextButton(
                key: const Key('bottom-link'),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouch)),
                onPressed: onLink,
                child: Text(link!, style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.red)),
              ),
            if (missing != null)
              InkWell(
                key: const Key('form-error-summary'),
                onTap: onMissingTap,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(color: AppColors.tintRed, borderRadius: BorderRadius.circular(12)),
                  child: Text(missing!, maxLines: 3, overflow: TextOverflow.ellipsis,
                      style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFFB42318))),
                ),
              )
            else if (status != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(status!, key: const Key('form-status'), textAlign: TextAlign.center,
                    style: AppTheme.manrope(size: 16, weight: FontWeight.w700, color: AppColors.inkSoft)),
              ),
            FilledButton(
              key: const Key('btn-submit'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(kMainButtonHeight),
                backgroundColor: danger ? const Color(0xFFB42318) : AppColors.brand,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                textStyle: AppTheme.sora(size: 18, weight: FontWeight.w800),
              ),
              onPressed: busy ? null : onPressed,
              child: busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(label),
            ),
            if (secondary != null) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                key: const Key('btn-secondary'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  side: const BorderSide(color: AppColors.inputBorder, width: 1.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  foregroundColor: AppColors.ink,
                  textStyle: AppTheme.manrope(size: 17, weight: FontWeight.w800),
                ),
                onPressed: busy ? null : onSecondary,
                child: Text(secondary!),
              ),
            ],
            if (footnote != null) ...[
              const SizedBox(height: 8),
              Text(footnote!, style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
            ],
          ]),
        ),
      );
}

/// Khung "Chưa làm được bước này": Vì sao / Bạn làm gì (bản phác 3-chung-20-Empty). Trả về khi tài xế bấm "Tôi hiểu rồi".
Future<void> showBlocked(BuildContext context, Blocked b, {String? callLabel, String? phone}) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.amber, width: 2)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(key: const Key('blocked-card'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFF8A5A00), size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text('Chưa làm được bước này', style: AppTheme.sora(size: 19))),
            ]),
            const SizedBox(height: 12),
            Text.rich(TextSpan(children: [
              TextSpan(text: 'Vì sao: ', style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
              TextSpan(text: b.why, style: AppTheme.manrope(size: 16)),
            ])),
            const SizedBox(height: 10),
            Text.rich(TextSpan(children: [
              TextSpan(text: 'Bạn làm gì: ', style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
              TextSpan(text: b.todo, style: AppTheme.manrope(size: 16)),
            ])),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('btn-understood'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(kMainButtonHeight)),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tôi hiểu rồi'),
            ),
            if ((phone ?? '').isNotEmpty) ...[
              const SizedBox(height: 10),
              SmallAction(icon: Icons.call_outlined, label: callLabel ?? 'Gọi', onTap: () => callPhone(phone!)),
            ],
          ]),
        ),
      ),
    );

/// Dòng hàng gọn: tên bên trái, số + đơn vị bên phải.
class GoodsRow extends StatelessWidget {
  const GoodsRow({super.key, required this.name, required this.qty, this.bold = false});
  final String name;
  final String qty;
  final bool bold;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(name, style: AppTheme.manrope(size: 16, weight: bold ? FontWeight.w800 : FontWeight.w500))),
          const SizedBox(width: 12),
          Text(qty, style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
        ]),
      );
}

String qtyUnit(num q, String? unit) {
  final s = q == q.roundToDouble() ? q.toInt().toString() : q.toString().replaceAll('.', ',');
  return [s, if ((unit ?? '').isNotEmpty) unit].join(' ');
}

/// Số điện thoại hiện có cho nút gọi (đợt B không mở rộng quyền xem số): người nhận tại bến (chỉ tài xế XECA) và người nhận ở
/// bưu điện. Thiếu số → null → không hiện nút.
String? stationPhone(RequestDetail d) => d.counterpart?.phone;

/// Rà đợt A (mục D): tiêu đề màn không bị cắt — xuống tối đa 2 dòng, tiêu đề dài thì chữ nhỏ lại (AppBar mặc định cắt "…").
class BarTitle extends StatelessWidget {
  const BarTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, key: const Key('bar-title'), maxLines: 2, softWrap: true,
      overflow: TextOverflow.visible, style: text.length > 22 ? AppTheme.sora(size: 17, weight: FontWeight.w800) : null);
}

/// Mở một màn nhập phía trên màn đang đứng. Màn nhập làm xong thì tự thay mình bằng màn "Xong" (kết quả true) — lúc đó màn
/// đang đứng rút khỏi ngăn (nằm dưới màn "Xong"), để "Về danh sách việc" không quay lại màn cũ. Không dùng pop: pop sẽ đóng
/// chính màn "Xong".
Future<void> pushThenLeave(BuildContext context, Widget screen) async {
  final self = ModalRoute.of(context);
  final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
  if (done != true || !context.mounted || self == null || !self.isActive) return;
  if (self.isCurrent) {
    Navigator.of(context).pop(true);
  } else {
    Navigator.of(context).removeRoute(self, true);
  }
}
