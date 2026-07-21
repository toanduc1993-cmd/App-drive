import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/cart_line.dart';
import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/ui_kit.dart';
import 'checkout_screen.dart';

/// ORD — Giỏ hàng (theo khu vực) → tạm tính → gửi đơn. Style theo prototype.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  Map<String, dynamic>? _preview;
  bool _previewing = false;

  Future<void> _runPreview(List<CartLine> lines) async {
    if (lines.isEmpty) {
      setState(() => _preview = null);
      return;
    }
    setState(() => _previewing = true);
    try {
      final data = await ref.read(memberApiProvider).preview(lines.map((l) => l.toApiLine()).toList());
      // Giá bậc thang: server trả giá đã chọn bậc theo số lượng → cập nhật lại dòng giỏ.
      final region = ref.read(regionProvider).current;
      if (region != null) {
        ref.read(cartProvider.notifier).applyPreviewPrices(region.id, (data['lines'] as List?) ?? const []);
      }
      if (mounted) setState(() => _preview = data);
    } catch (_) {
      if (mounted) setState(() => _preview = null);
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final region = ref.watch(regionProvider).current;
    ref.watch(cartProvider);
    final lines = region == null ? <CartLine>[] : ref.read(cartProvider.notifier).linesFor(region.id);
    final subtotal = region == null ? 0 : ref.read(cartProvider.notifier).totalFor(region.id);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          _header(context, region?.name, lines.isNotEmpty ? () => ref.read(cartProvider.notifier).clear(region!.id) : null),
          Expanded(
            child: lines.isEmpty
                ? _empty()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    children: [for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 12), child: _lineCard(region!.id, l))],
                  ),
          ),
          if (lines.isNotEmpty) _summaryBar(context, region!.id, lines, subtotal),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String? regionName, VoidCallback? onClear) {
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFEEF1F5)))),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Row(
            children: [
              if (Navigator.of(context).canPop())
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _iconBtn(Icons.chevron_left, () => Navigator.of(context).pop()),
                ),
              Text('Giỏ hàng', style: AppTheme.sora(size: 21, weight: FontWeight.w800)),
              const Spacer(),
              if (regionName != null)
                Flexible(
                  child: Text(regionName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.manrope(size: 14, weight: FontWeight.w600, color: AppColors.muted)),
                ),
              if (onClear != null)
                IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.muted), onPressed: onClear),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconBtn(IconData i, VoidCallback onTap) => Material(
        color: AppColors.tintGrey,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: SizedBox(width: 44, height: 44, child: Icon(i, color: AppColors.ink))),
      );

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(color: const Color(0xFFEAF0F7), borderRadius: BorderRadius.circular(28)),
              child: const Icon(Icons.shopping_cart_outlined, size: 46, color: Color(0xFF9DB0C6)),
            ),
            const SizedBox(height: 20),
            Text('Giỏ hàng đang trống', style: AppTheme.sora(size: 19, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Thêm sản phẩm từ danh mục để bắt đầu đặt hàng.', textAlign: TextAlign.center, style: AppTheme.manrope(size: 15, color: AppColors.muted)),
          ],
        ),
      ),
    );
  }

  Widget _lineCard(int regionId, CartLine l) {
    final cart = ref.read(cartProvider.notifier);
    return AppCard(
      radius: 18,
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProductThumb(url: l.image, fallbackText: l.code, size: 70),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.manrope(size: 15, weight: FontWeight.w700, height: 1.3))),
                    GestureDetector(
                      onTap: () async {
                        cart.removeLine(regionId, l.product, l.unit);
                        await _runPreview(cart.linesFor(regionId));
                      },
                      child: const Icon(Icons.close, size: 20, color: Color(0xFFB8C2CF)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text('${formatVnd(l.price)}/${l.unitName}', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    QtyStepper(
                      qty: l.quantity,
                      onDec: () async {
                        cart.setQuantity(regionId, l.product, l.unit, l.quantity - 1);
                        await _runPreview(cart.linesFor(regionId));
                      },
                      onInc: () async {
                        cart.setQuantity(regionId, l.product, l.unit, l.quantity + 1);
                        await _runPreview(cart.linesFor(regionId));
                      },
                    ),
                    Text(formatVnd(l.lineTotal), style: AppTheme.sora(size: 18, weight: FontWeight.w800)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryBar(BuildContext context, int regionId, List<CartLine> lines, num subtotal) {
    final total = (_preview?['total_receivable'] as num?) ?? (_preview?['total_cost'] as num?) ?? subtotal;
    final discount = (_preview?['discount'] as num?) ?? 0;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFEEF1F5))),
        boxShadow: [BoxShadow(color: Color(0x0F122850), blurRadius: 20, offset: Offset(0, -6))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _row('Tiền hàng', formatVnd(subtotal), AppColors.ink),
              if (discount > 0) _row('Chiết khấu', '-${formatVnd(discount)}', AppColors.green),
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: DashedDivider()),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Tổng thanh toán', style: AppTheme.manrope(size: 16, weight: FontWeight.w700)),
                  Text(_previewing ? '...' : formatVnd(total), style: AppTheme.sora(size: 23, weight: FontWeight.w800, color: AppColors.brand)),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CheckoutScreen())),
                child: const Text('Tiến hành đặt hàng'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String l, String v, Color vc) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(l, style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
            Text(v, style: AppTheme.manrope(size: 15, weight: FontWeight.w600, color: vc)),
          ],
        ),
      );
}

/// Đường kẻ đứt (phân tách tổng tiền).
class DashedDivider extends StatelessWidget {
  const DashedDivider({super.key});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      const dash = 5.0, gap = 4.0;
      final count = (c.maxWidth / (dash + gap)).floor();
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(count, (_) => Container(width: dash, height: 1, color: const Color(0xFFE1E7EF))),
      );
    });
  }
}
