import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/product.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../providers/session_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/ui_kit.dart';
import '../catalog/product_detail_screen.dart';
import '../debt/debt_screen.dart';
import '../notifications/notifications_screen.dart';
import '../promotions/promotions_screen.dart';
import '../wallet/wallet_screen.dart';
import 'region_selector.dart';

/// Trang chủ — theo prototype: header, thẻ công nợ/điểm, menu lưới, hero, gợi ý.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, required this.onNavigate});
  final void Function(int tab) onNavigate;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  num? _debt;
  num? _points;
  Future<List<Product>>? _suggest;

  @override
  void initState() {
    super.initState();
    _loadStats();
    _suggest = ref.read(memberApiProvider).catalogProducts(limit: 8);
  }

  Future<void> _loadStats() async {
    final api = ref.read(memberApiProvider);
    try {
      final fin = await api.financeSummary();
      final lia = (fin['liabilities'] as Map?)?.cast<String, dynamic>();
      if (mounted) setState(() => _debt = (lia?['amount'] as num?) ?? (lia?['liabilities'] as num?) ?? (lia?['total'] as num?) ?? 0);
    } catch (_) {}
    try {
      final w = await api.wallet();
      if (mounted) setState(() => _points = (w['balance'] as num?) ?? 0);
    } catch (_) {}
  }

  void _soon() => ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text('Tính năng đang được phát triển')));

  void _push(Widget s) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => s));

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(sessionProvider).profile;
    final name = profile?.customerName.isNotEmpty == true ? profile!.customerName : (profile?.name ?? 'Thành viên');
    final region = ref.watch(regionProvider).current;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Header
        GradientHeader(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 46),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(14)),
                    alignment: Alignment.center,
                    child: Text(_initials(name), style: AppTheme.sora(size: 18, weight: FontWeight.w800, color: Colors.white)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Xin chào,', style: AppTheme.manrope(size: 14, color: Colors.white70)),
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.sora(size: 19, weight: FontWeight.w800, color: Colors.white)),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _push(const NotificationsScreen()),
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(14)),
                      child: const Icon(Icons.notifications_none_rounded, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (region != null) const RegionSelector(light: true),
            ],
          ),
        ),
        // Thẻ công nợ / điểm (đè lên header)
        Transform.translate(
          offset: const Offset(0, -30),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              radius: 20,
              padding: const EdgeInsets.all(18),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(child: _stat('Công nợ hiện tại', _debt, AppColors.red, () => _push(const DebtScreen()))),
                    const VerticalDivider(width: 24, color: AppColors.line),
                    Expanded(child: _stat('Điểm tích lũy', _points, AppColors.brand, () => _push(const WalletScreen()), isPoint: true)),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Menu lưới
        Transform.translate(
          offset: const Offset(0, -14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              radius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
              child: GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 14,
                childAspectRatio: 0.82,
                children: [
                  MenuGridItem(icon: Icons.grid_view_rounded, label: 'Danh mục', color: AppColors.brand, bg: AppColors.tintBlue, onTap: () => widget.onNavigate(1)),
                  MenuGridItem(icon: Icons.refresh_rounded, label: 'Đặt lại đơn', color: AppColors.green, bg: AppColors.tintGreen, onTap: () => widget.onNavigate(3)),
                  MenuGridItem(icon: Icons.local_offer_outlined, label: 'Khuyến mãi', color: AppColors.red, bg: AppColors.tintRed, onTap: () => _push(const PromotionsScreen())),
                  MenuGridItem(icon: Icons.credit_card_rounded, label: 'Công nợ', color: AppColors.amber, bg: AppColors.tintAmber, onTap: () => _push(const DebtScreen())),
                  MenuGridItem(icon: Icons.stars_rounded, label: 'Tích điểm', color: AppColors.purple, bg: AppColors.tintPurple, onTap: () => _push(const WalletScreen())),
                  MenuGridItem(icon: Icons.card_giftcard_rounded, label: 'Đổi quà', color: AppColors.red, bg: AppColors.tintRed, onTap: _soon),
                  MenuGridItem(icon: Icons.bar_chart_rounded, label: 'Báo cáo', color: AppColors.green, bg: AppColors.tintGreen, onTap: _soon),
                ],
              ),
            ),
          ),
        ),
        // Hero ưu đãi
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: AppGradients.hero, borderRadius: BorderRadius.circular(20)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ƯU ĐÃI TUẦN NÀY', style: AppTheme.manrope(size: 12, weight: FontWeight.w700, color: Colors.white70)),
                      const SizedBox(height: 6),
                      Text('Nhiều chương trình khuyến mãi hấp dẫn', style: AppTheme.sora(size: 18, weight: FontWeight.w800, color: Colors.white, height: 1.25)),
                      const SizedBox(height: 14),
                      GestureDetector(
                        onTap: _soon,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11)),
                          child: Text('Xem tất cả ưu đãi', style: AppTheme.manrope(size: 13.5, weight: FontWeight.w700, color: AppColors.ink)),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.local_offer, size: 52, color: Colors.white38),
              ],
            ),
          ),
        ),
        // Gợi ý cho bạn
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 16, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Gợi ý cho bạn', style: AppTheme.sora(size: 19, weight: FontWeight.w800)),
              GestureDetector(onTap: () => widget.onNavigate(1), child: Text('Xem tất cả', style: AppTheme.manrope(size: 14, weight: FontWeight.w700, color: AppColors.brand))),
            ],
          ),
        ),
        SizedBox(height: 240, child: _suggestions()),
      ],
    );
  }

  Widget _stat(String label, num? value, Color color, VoidCallback onTap, {bool isPoint = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Text(label, style: AppTheme.manrope(size: 13, weight: FontWeight.w600, color: AppColors.muted)),
          const SizedBox(height: 6),
          Text(
            value == null ? '—' : (isPoint ? '${formatVnd(value).replaceAll(' ₫', '')} đ' : formatVnd(value)),
            style: AppTheme.sora(size: 19, weight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }

  Widget _suggestions() {
    return FutureBuilder<List<Product>>(
      future: _suggest,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snap.data ?? const [];
        if (items.isEmpty) return const SizedBox.shrink();
        return ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) => _suggestCard(items[i]),
        );
      },
    );
  }

  Widget _suggestCard(Product p) {
    return GestureDetector(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductDetailScreen(productId: p.id))),
      child: Container(
        width: 158,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: AppShadow.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductThumb(url: p.image, fallbackText: p.code, size: 134),
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.manrope(size: 14, weight: FontWeight.w600, height: 1.3)),
            ),
            Text('${p.hasPriceRange ? 'từ ' : ''}${formatVnd(p.displayPrice)}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: AppTheme.sora(size: 16, weight: FontWeight.w800, color: AppColors.brand)),
          ],
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (parts.isEmpty) return 'BT';
    if (parts.length == 1) return parts.first.substring(0, parts.first.length.clamp(0, 2)).toUpperCase();
    return (parts[parts.length - 2][0] + parts.last[0]).toUpperCase();
  }
}
