import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/product.dart';
import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../utils/cart_helpers.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/product_gallery.dart';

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
          final price = _unit?.price ?? p.price;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ProductGallery(productId: p.id, fallbackUrl: p.image),
              const SizedBox(height: 16),
              Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('Mã: ${p.code}', style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 12),
              Text(formatVnd(price), style: const TextStyle(fontSize: 22, color: Colors.blue, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(p.inStock ? 'Còn hàng · Tồn khả dụng: ${p.instock}' : 'Tạm hết hàng',
                  style: TextStyle(color: p.inStock ? const Color(0xFF1E9E5A) : const Color(0xFFD64545), fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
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
              FilledButton.icon(
                onPressed: () => _addToCart(p),
                icon: const Icon(Icons.add_shopping_cart),
                label: const Text('Thêm vào giỏ'),
              ),
            ],
          );
        },
      ),
    );
  }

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

  void _addToCart(Product p) {
    final region = ref.read(regionProvider).current;
    if (region == null) return;
    final line = buildCartLine(p, unit: _unit, quantity: _qty);
    if (line.unit <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sản phẩm chưa cấu hình đơn vị tính')),
      );
      return;
    }
    ref.read(cartProvider.notifier).addLine(region.id, line);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã thêm $_qty ${p.name}')),
    );
    Navigator.of(context).pop();
  }
}
