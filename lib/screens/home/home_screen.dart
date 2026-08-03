import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/product.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../providers/session_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/banner_carousel.dart';
import '../../widgets/ui_kit.dart';
import '../catalog/product_detail_screen.dart';
import '../debt/debt_screen.dart';
import '../notifications/notifications_screen.dart';
import '../promotions/post_detail_screen.dart';
import '../promotions/promotions_screen.dart';
import '../reports/reports_screen.dart';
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
  List<Map<String, dynamic>> _banners = const [];

  @override
  void initState() {
    super.initState();
    _loadStats();
    _loadBanners();
    _suggest = ref.read(memberApiProvider).catalogProducts(limit: 8);
  }

  /// Vị trí do admin chọn: banner làm ẢNH NỀN MỜ ở đầu trang (bt.member.banner.position).
  static const _headerPosition = 'home_header';

  static bool _isHeader(Map<String, dynamic> b) => (b['position'] ?? '').toString() == _headerPosition;

  /// Banner nền header — bản ghi đầu tiên (API đã sắp theo sort_order giảm dần).
  /// Admin không cấu hình ⇒ null ⇒ header giữ nguyên nền gradient xanh.
  Map<String, dynamic>? get _headerBanner {
    for (final b in _banners) {
      if (_isHeader(b)) return b;
    }
    return null;
  }

  /// Banner cho băng carousel giữa trang — loại bỏ banner đã dùng làm nền header.
  List<Map<String, dynamic>> get _carouselBanners => _banners.where((b) => !_isHeader(b)).toList();

  Future<void> _loadBanners() async {
    try {
      final b = await ref.read(memberApiProvider).banners();
      if (mounted) setState(() => _banners = b);
    } catch (_) {
      // Không có banner / lỗi mạng → trang chủ vẫn chạy, chỉ ẩn khối banner.
    }
  }

  /// Điều hướng theo cấu hình banner (link_type: post | product | url | none).
  Future<void> _openBanner(Map<String, dynamic> b) async {
    final type = (b['link_type'] ?? 'none').toString();
    final value = (b['link_value'] ?? '').toString();
    if (type == 'none' || value.isEmpty) return;
    if (type == 'post') {
      final id = int.tryParse(value);
      if (id != null) _push(PostDetailScreen(postId: id));
    } else if (type == 'product') {
      final id = int.tryParse(value);
      if (id != null) _push(ProductDetailScreen(productId: id));
    } else if (type == 'url') {
      final uri = Uri.tryParse(value.startsWith('http') ? value : 'https://$value');
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }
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
    final headerBg = _headerBanner;
    final carousel = _carouselBanners;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Header — nền là ảnh banner mờ nếu admin có cấu hình, không thì gradient xanh.
        GradientHeader(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 46),
          backgroundImageUrl: (headerBg?['image_url'] ?? '').toString(),
          // Độ mờ / độ phủ do admin chỉnh; backend đã kẹp biên, thiếu field thì dùng mặc định.
          blurSigma: (headerBg?['blur_sigma'] as num?)?.toDouble() ?? 6,
          overlayOpacity: ((headerBg?['overlay_opacity'] as num?)?.toDouble() ?? 55) / 100,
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
                // 3 cột cho 5 mục → hàng 3 + hàng 2 (cân đối hơn 4+1).
                // Ô rộng hơn nên tăng childAspectRatio (0.82 × 4/3) để chiều cao giữ như cũ.
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 14,
                childAspectRatio: 1.1,
                children: [
                  MenuGridItem(icon: Icons.grid_view_rounded, label: 'Danh mục', color: AppColors.brand, bg: AppColors.tintBlue, onTap: () => widget.onNavigate(1)),
                  MenuGridItem(icon: Icons.refresh_rounded, label: 'Đặt lại đơn', color: AppColors.green, bg: AppColors.tintGreen, onTap: () => widget.onNavigate(3)),
                  MenuGridItem(icon: Icons.local_offer_outlined, label: 'Khuyến mãi', color: AppColors.red, bg: AppColors.tintRed, onTap: () => _push(const PromotionsScreen())),
                  // Bỏ "Công nợ" và "Tích điểm": đã bấm được ở 2 thẻ "Công nợ hiện tại" / "Điểm tích lũy" phía trên.
                  MenuGridItem(icon: Icons.card_giftcard_rounded, label: 'Đổi quà', color: AppColors.red, bg: AppColors.tintRed, onTap: _soon),
                  MenuGridItem(icon: Icons.bar_chart_rounded, label: 'Báo cáo', color: AppColors.green, bg: AppColors.tintGreen, onTap: () => _push(const ReportsScreen())),
                ],
              ),
            ),
          ),
        ),
        // Banner do admin cấu hình; chưa có banner thì rơi về khối ưu đãi tĩnh (trang chủ
        // không bao giờ trống khoảng này).
        if (carousel.isNotEmpty)
          BannerCarousel(banners: carousel, onTap: _openBanner)
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: GestureDetector(
              onTap: () => _push(const PromotionsScreen()),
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
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11)),
                            child: Text('Xem tất cả ưu đãi', style: AppTheme.manrope(size: 13.5, weight: FontWeight.w700, color: AppColors.ink)),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.local_offer, size: 52, color: Colors.white38),
                  ],
                ),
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
            ProductThumb(url: p.listImage, fallbackText: p.code, size: 134),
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
