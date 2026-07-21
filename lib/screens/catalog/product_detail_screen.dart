import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/cart_line.dart';
import '../../models/product.dart';
import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../utils/cart_helpers.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/product_gallery.dart';
import '../cart/checkout_screen.dart';

/// PDP-01..04 — Chi tiết SP: ảnh, thông số, bậc giá, tồn, thêm vào giỏ.
class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final int productId;

  @override
  ConsumerState<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  late Future<Product> _future;
  ProductUnit? _unit;
  int _qty = 1;
  bool _buying = false; // chặn bấm "Mua ngay" 2 lần khi màn xác nhận đang mở

  @override
  void initState() {
    super.initState();
    _future = ref.read(memberApiProvider).productDetail(widget.productId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết sản phẩm')),
      body: FutureBuilder<Product>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(message: '${snap.error}');
          }
          final p = snap.data!;
          _unit ??= p.defaultUnit;
          // Giá đơn vị đang chọn; chưa cấu hình (0) thì lấy giá bậc đầu tiên để không hiện "0 ₫".
          final unitPrice = _unit?.price ?? p.price;
          final price = unitPrice > 0 ? unitPrice : p.displayPrice;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ProductGallery(productId: p.id, fallbackUrl: p.image),
              const SizedBox(height: 16),
              Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('Mã: ${p.code}', style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  if (p.hasPriceRange)
                    const Padding(
                      padding: EdgeInsets.only(right: 4),
                      child: Text('từ', style: TextStyle(fontSize: 14, color: Colors.grey)),
                    ),
                  Text(formatVnd(price), style: const TextStyle(fontSize: 22, color: Colors.blue, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
              // Combo: không hiện trạng thái tồn kho (tồn tính theo linh kiện).
              if (!p.isCombo)
                Text(p.inStock ? 'Còn hàng · Tồn khả dụng: ${p.instock}' : 'Tạm hết hàng',
                    style: TextStyle(color: p.inStock ? const Color(0xFF1E9E5A) : const Color(0xFFD64545), fontWeight: FontWeight.w600)),
              if (!p.isCombo) const SizedBox(height: 16),
              // Combo → liệt kê thành phần bên trong.
              if (p.isCombo && p.comboItems.isNotEmpty) ...[
                const Text('Thành phần combo', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...p.comboItems.map((it) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 3, right: 8),
                            child: Icon(Icons.inventory_2_outlined, size: 16, color: Color(0xFF6B7C93)),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(it.name.isEmpty ? it.code : it.name, style: const TextStyle(height: 1.3)),
                                if (it.code.isNotEmpty)
                                  Text(it.code, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('× ${it.qtyText}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    )),
                const SizedBox(height: 16),
              ],
              // Giá bậc thang → mua càng nhiều giá càng tốt.
              if (p.hasTierPricing) ...[
                const Text('Giá theo số lượng', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...p.tiers.map((t) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Hiển thị theo ĐƠN VỊ đã cấu hình trong bảng giá (vd "Từ 1 Thùng (10)"),
                          // không quy nhỏ về ĐVCB. Bậc không đặt đơn vị → dùng ĐVT của SP.
                          Text(
                            'Từ ${_fmtQty(t.minQtyUnit)} ${t.unitName.isNotEmpty ? t.unitName : p.unitName}'.trimRight(),
                            style: const TextStyle(color: Color(0xFF44546A)),
                          ),
                          Text(formatVnd(t.priceUnit ?? t.price ?? 0),
                              style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.blue)),
                        ],
                      ),
                    )),
                const SizedBox(height: 4),
                const Text('Giá áp theo tổng số lượng đặt của sản phẩm này.',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 16),
              ],
              if (p.description.isNotEmpty) ...[
                const Text('Mô tả', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(p.description, style: const TextStyle(height: 1.5, color: Color(0xFF44546A))),
                const SizedBox(height: 16),
              ],
              if (_hasSpecs(p)) ...[
                const Text('Thông số', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                _specRow('Quy cách / trọng lượng', p.weight != null ? '${p.weight} kg' : null),
                _specRow('Xuất xứ', p.origin.isNotEmpty ? p.origin : null),
                _specRow('Mã nhà sản xuất', p.manufacturerCode.isNotEmpty ? p.manufacturerCode : null),
                _specRow('Barcode', p.barcode.isNotEmpty ? p.barcode : null),
                const SizedBox(height: 16),
              ],
              if (p.units.length > 1) ...[
                const Text('Đơn vị tính', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: p.units
                      .map((u) => ChoiceChip(
                            label: Text('${u.displayName} · ${formatVnd(u.price)}'),
                            selected: _unit?.id == u.id,
                            onSelected: (_) => setState(() => _unit = u),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  const Text('Số lượng'),
                  const Spacer(),
                  IconButton(onPressed: () => setState(() => _qty = _qty > 1 ? _qty - 1 : 1), icon: const Icon(Icons.remove_circle_outline)),
                  Text('$_qty', style: const TextStyle(fontSize: 18)),
                  IconButton(onPressed: () => setState(() => _qty += 1), icon: const Icon(Icons.add_circle_outline)),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _addToCart(p),
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Thêm vào giỏ'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _buying ? null : () => _buyNow(p),
                      icon: _buying
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.bolt),
                      label: const Text('Mua ngay'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// Số lượng gọn: bỏ phần thập phân thừa (1.000 → 1).
  String _fmtQty(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  bool _hasSpecs(Product p) =>
      p.weight != null || p.origin.isNotEmpty || p.manufacturerCode.isNotEmpty || p.barcode.isNotEmpty;

  Widget _specRow(String label, String? value) {
    if (value == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 160, child: Text(label, style: const TextStyle(color: Colors.grey))),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }

  /// Dòng giỏ từ SP đang xem (đơn vị + số lượng đã chọn). Null = chưa cấu hình ĐVT
  /// → báo người dùng, không cho đặt (preview/tạo đơn sẽ bị BE chặn "sai đơn vị tính").
  CartLine? _lineForSelection(Product p) {
    final line = buildCartLine(p, unit: _unit, quantity: _qty);
    if (line.unit <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sản phẩm chưa cấu hình đơn vị tính')),
      );
      return null;
    }
    return line;
  }

  void _addToCart(Product p) {
    final region = ref.read(regionProvider).current;
    if (region == null) return;
    final line = _lineForSelection(p);
    if (line == null) return;
    ref.read(cartProvider.notifier).addLine(region.id, line);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã thêm $_qty ${p.name}')),
    );
    Navigator.of(context).pop();
  }

  /// Mua nhanh: bỏ qua giỏ, sang thẳng màn xác nhận đơn với ĐÚNG SP đang xem.
  /// Giỏ hiện có giữ nguyên — đơn này chỉ gồm dòng vừa chọn.
  Future<void> _buyNow(Product p) async {
    final region = ref.read(regionProvider).current;
    if (region == null) return;
    final line = _lineForSelection(p);
    if (line == null) return;
    setState(() => _buying = true);
    try {
      final ordered = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => CheckoutScreen(lines: [line])),
      );
      if (ordered == true && mounted) Navigator.of(context).pop(); // đặt xong → đóng trang SP
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }
}
