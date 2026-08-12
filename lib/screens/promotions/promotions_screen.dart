import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import 'post_detail_screen.dart';

/// PRM-01 — Bài viết khuyến mãi do admin soạn.
class PromotionsScreen extends ConsumerStatefulWidget {
  const PromotionsScreen({super.key});

  @override
  ConsumerState<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends ConsumerState<PromotionsScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  /// Chỉ lấy BÀI VIẾT khuyến mại (admin soạn, có ảnh/nội dung).
  /// Không hiện chương trình KM từ sale_promo.
  Future<List<Map<String, dynamic>>> _load() {
    // Màn này chỉ hiện bài KHUYẾN MÃI; tin tức/hướng dẫn dùng loại khác.
    return ref.read(memberApiProvider).posts(category: 'promotion');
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
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final posts = snap.data;
                  if (posts == null || posts.isEmpty) {
                    return ListView(children: [
                      const SizedBox(height: 120),
                      Icon(Icons.local_offer_outlined, size: 64, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      Center(child: Text('Chưa có bài viết khuyến mãi', style: AppTheme.manrope(color: AppColors.muted))),
                    ]);
                  }
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Bài viết do admin soạn — có ảnh, mở ra đọc chi tiết.
                      for (final p in posts) ...[_postTile(p), const SizedBox(height: 12)],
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
}
