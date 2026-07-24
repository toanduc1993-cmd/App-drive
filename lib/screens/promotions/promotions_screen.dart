import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import 'post_detail_screen.dart';

/// Dữ liệu màn khuyến mãi: bài viết (admin soạn) + chương trình KM đang hiệu lực.
class _PromoData {
  const _PromoData({required this.posts, required this.promos});
  final List<Map<String, dynamic>> posts;
  final List<Map<String, dynamic>> promos;
  bool get isEmpty => posts.isEmpty && promos.isEmpty;
}

/// PRM-01 — Chương trình khuyến mãi đang áp dụng.
class PromotionsScreen extends ConsumerStatefulWidget {
  const PromotionsScreen({super.key});

  @override
  ConsumerState<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends ConsumerState<PromotionsScreen> {
  late Future<_PromoData> _future;

  /// Gộp 2 nguồn: BÀI VIẾT khuyến mại (admin soạn, có ảnh/nội dung) + CHƯƠNG TRÌNH KM
  /// đang hiệu lực từ sale_promo. Một nguồn lỗi không làm mất nguồn kia.
  Future<_PromoData> _load() async {
    final api = ref.read(memberApiProvider);
    List<Map<String, dynamic>> posts = const [];
    List<Map<String, dynamic>> promos = const [];
    try {
      // Màn này chỉ hiện bài KHUYẾN MÃI; tin tức/hướng dẫn dùng loại khác.
      posts = await api.posts(category: 'promotion');
    } catch (_) {}
    try {
      promos = await api.promotions();
    } catch (_) {}
    return _PromoData(posts: posts, promos: promos);
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _future = f);
    await f;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Khuyến mãi'),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<_PromoData>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final data = snap.data;
                  if (data == null || data.isEmpty) {
                    return ListView(children: [
                      const SizedBox(height: 120),
                      Icon(Icons.local_offer_outlined, size: 64, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      Center(child: Text('Chưa có chương trình khuyến mãi', style: AppTheme.manrope(color: AppColors.muted))),
                    ]);
                  }
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Bài viết do admin soạn — có ảnh, mở ra đọc chi tiết.
                      for (final p in data.posts) ...[_postTile(p), const SizedBox(height: 12)],
                      if (data.posts.isNotEmpty && data.promos.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('Chương trình đang áp dụng',
                            style: AppTheme.sora(size: 16, weight: FontWeight.w800)),
                        const SizedBox(height: 10),
                      ],
                      for (final p in data.promos) ...[_tile(p), const SizedBox(height: 12)],
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Thẻ BÀI VIẾT khuyến mại (ảnh + tiêu đề + tóm tắt) → mở chi tiết.
  Widget _postTile(Map<String, dynamic> p) {
    final img = (p['image_url'] ?? '').toString();
    final summary = (p['summary'] ?? '').toString();
    return AppCard(
      radius: 18,
      padding: EdgeInsets.zero,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PostDetailScreen(
          postId: (p['id'] as num).toInt(),
          title: (p['title'] ?? '').toString(),
        ),
      )),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (img.isNotEmpty)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
              child: CachedNetworkImage(
                imageUrl: img,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${p['title'] ?? ''}',
                    style: AppTheme.manrope(size: 16, weight: FontWeight.w700, height: 1.3)),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.manrope(size: 14, color: AppColors.secondary, height: 1.35)),
                ],
                const SizedBox(height: 8),
                Text('Xem chi tiết →',
                    style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: AppColors.brand)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> p) {
    final name = (p['name'] ?? p['title'] ?? 'Chương trình khuyến mãi').toString();
    final desc = (p['notes'] ?? p['description'] ?? p['note'] ?? '').toString();
    final from = (p['effective_date'] ?? p['from_date'] ?? '').toString();
    final to = (p['expires_date'] ?? p['to_date'] ?? '').toString();
    return AppCard(
      radius: 18,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconTile(icon: Icons.local_offer_rounded, color: AppColors.red, bg: AppColors.tintRed, size: 48, iconSize: 24),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppTheme.manrope(size: 16, weight: FontWeight.w700, height: 1.3)),
                if (desc.isNotEmpty) ...[const SizedBox(height: 4), Text(desc, style: AppTheme.manrope(size: 14, color: AppColors.secondary, height: 1.35))],
                if (from.isNotEmpty || to.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Hiệu lực: ${_d(from)}${to.isNotEmpty ? ' → ${_d(to)}' : ''}', style: AppTheme.manrope(size: 12.5, color: AppColors.muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _d(String iso) {
    if (iso.isEmpty) return '';
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    } catch (_) {
      return iso;
    }
  }
}
