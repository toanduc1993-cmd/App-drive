import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/product.dart';
import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/cart_helpers.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import '../cart/cart_screen.dart';
import '../home/region_selector.dart';
import 'product_detail_screen.dart';

/// CAT-01..04 — Danh mục theo khu vực × nhóm. Tìm kiếm + infinite scroll (20/lần).
class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  static const _pageSize = 20;

  final _search = TextEditingController();
  final _scroll = ScrollController();

  final List<Product> _products = [];
  final Set<int> _ids = {};
  int _offset = 0;
  bool _loading = false;
  bool _hasMore = true;
  bool _firstLoad = true;
  String? _error;
  int? _regionId;

  // CAT-01 — lọc theo ngành hàng
  List<Map<String, dynamic>> _categories = [];
  int? _categoryId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final cats = await ref.read(memberApiProvider).categories();
      if (mounted) setState(() => _categories = cats);
    } catch (_) {}
  }

  void _selectCategory(int? id) {
    if (_categoryId == id) return;
    setState(() => _categoryId = id);
    _resetAndLoad();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) _loadMore();
  }

  Future<void> _resetAndLoad() async {
    setState(() {
      _products.clear();
      _ids.clear();
      _offset = 0;
      _hasMore = true;
      _firstLoad = true;
      _error = null;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    try {
      final page = await ref.read(memberApiProvider).catalogProducts(q: _search.text.trim(), categoryId: _categoryId, limit: _pageSize, offset: _offset);
      final fresh = page.where((p) => _ids.add(p.id)).toList();
      setState(() {
        _products.addAll(fresh);
        _offset += page.length;
        _hasMore = page.length >= _pageSize;
        _firstLoad = false;
        _error = null;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
        _firstLoad = false;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openCart() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CartScreen()));

  @override
  Widget build(BuildContext context) {
    final region = ref.watch(regionProvider).current;
    if (region != null && region.id != _regionId) {
      _regionId = region.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resetAndLoad();
      });
    }

    ref.watch(cartProvider);
    final cartCount = region == null ? 0 : ref.read(cartProvider.notifier).countFor(region.id);
    final cartTotal = region == null ? 0 : ref.read(cartProvider.notifier).totalFor(region.id);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          _header(region?.name),
          Expanded(child: _buildList()),
          if (cartCount > 0) _cartBar(cartCount, cartTotal),
        ],
      ),
    );
  }

  Widget _header(String? regionName) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFEEF1F5))),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Danh mục', style: AppTheme.sora(size: 21, weight: FontWeight.w800)),
                  const SizedBox(width: 12),
                  // Flexible: chip khu vực co lại khi tên dài, thay vì tràn ra ngoài.
                  const Flexible(child: Align(alignment: Alignment.centerRight, child: RegionSelector())),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: AppColors.tintGrey, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    const Icon(Icons.search, size: 20, color: AppColors.muted),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _resetAndLoad(),
                        style: AppTheme.manrope(size: 16, weight: FontWeight.w500),
                        decoration: const InputDecoration(
                          isCollapsed: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: 'Tìm sản phẩm, mã SKU...',
                        ),
                      ),
                    ),
                    if (_search.text.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _search.clear();
                          _resetAndLoad();
                        },
                        child: const Icon(Icons.close, size: 18, color: AppColors.muted),
                      ),
                  ],
                ),
              ),
              if (_categories.isNotEmpty) ...[
                const SizedBox(height: 12),
                _categoryChips(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryChips() {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          if (i == 0) return _chip('Tất cả', _categoryId == null, () => _selectCategory(null));
          final c = _categories[i - 1];
          final id = (c['id'] as num?)?.toInt();
          return _chip('${c['name'] ?? ''}', _categoryId == id, () => _selectCategory(id));
        },
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.brand : AppColors.tintGrey,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(label, style: AppTheme.manrope(size: 14, weight: FontWeight.w600, color: active ? Colors.white : AppColors.secondary)),
      ),
    );
  }

  Widget _buildList() {
    if (_firstLoad && _loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _products.isEmpty) return ErrorView(message: _error!, onRetry: _resetAndLoad);
    if (_products.isEmpty) return Center(child: Text('Không có sản phẩm phù hợp', style: AppTheme.manrope(color: AppColors.muted)));
    return RefreshIndicator(
      onRefresh: _resetAndLoad,
      child: ListView.separated(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        itemCount: _products.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => i >= _products.length ? _footer() : _ProductTile(key: ValueKey(_products[i].id), product: _products[i], regionId: _regionId),
      ),
    );
  }

  Widget _footer() {
    if (_loading) return const Padding(padding: EdgeInsets.all(16), child: Center(child: SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))));
    if (!_hasMore) return Padding(padding: const EdgeInsets.all(16), child: Center(child: Text('— Hết ${_products.length} sản phẩm —', style: AppTheme.manrope(size: 13, color: AppColors.muted))));
    return const SizedBox(height: 40);
  }

  Widget _cartBar(int count, num total) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Material(
          color: AppColors.brand,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _openCart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  const Icon(Icons.shopping_cart, color: Colors.white, size: 22),
                  const SizedBox(width: 10),
                  Text('$count sản phẩm', style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: Colors.white)),
                  const Spacer(),
                  Text(formatVnd(total), style: AppTheme.sora(size: 17, weight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductTile extends ConsumerWidget {
  const _ProductTile({super.key, required this.product, required this.regionId});
  final Product product;
  final int? regionId;

  void _add(BuildContext context, WidgetRef ref) {
    final line = buildCartLine(product);
    if (line.unit <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sản phẩm chưa cấu hình đơn vị tính')));
      return;
    }
    ref.read(cartProvider.notifier).addLine(regionId!, line);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã thêm ${product.name}'), duration: const Duration(seconds: 1)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      radius: 18,
      padding: const EdgeInsets.all(12),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductDetailScreen(productId: product.id))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProductThumb(url: product.listImage, fallbackText: product.code, size: 88),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.manrope(size: 16, weight: FontWeight.w700, height: 1.3)),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Text(product.code, style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                    // Combo: tồn tính theo linh kiện, không có tồn riêng → KHÔNG hiện nhãn "Hết/Còn hàng".
                    if (!product.isCombo) ...[
                      const SizedBox(width: 8),
                      _stockBadge(product),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: RichText(
                        text: TextSpan(children: [
                          // Có nhiều bậc giá → "từ X" (X = giá ở bậc nhỏ nhất).
                          if (product.hasPriceRange)
                            TextSpan(text: 'từ ', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                          TextSpan(text: formatVnd(product.displayPrice), style: AppTheme.sora(size: 19, weight: FontWeight.w800, color: AppColors.brand)),
                          if (product.unitName.isNotEmpty)
                            TextSpan(text: ' /${product.unitName}', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                        ]),
                      ),
                    ),
                    _addButton(context, ref),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stockBadge(Product p) {
    final ok = p.inStock;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: ok ? AppColors.tintGreen : AppColors.tintRed,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        ok ? 'Còn hàng' : 'Hết hàng',
        style: AppTheme.manrope(size: 11.5, weight: FontWeight.w700, color: ok ? AppColors.green : AppColors.red),
      ),
    );
  }

  Widget _addButton(BuildContext context, WidgetRef ref) {
    return Material(
      color: regionId == null ? AppColors.line : AppColors.brand,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: regionId == null ? null : () => _add(context, ref),
        child: const SizedBox(width: 42, height: 42, child: Icon(Icons.add, color: Colors.white, size: 24)),
      ),
    );
  }
}
