import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

import '../providers/providers.dart';

/// PDP-02 — Gallery ảnh sản phẩm: vuốt nhiều ảnh + chạm để phóng to toàn màn hình.
/// Lấy ảnh phụ qua `product_images`; nếu chưa có → dùng ảnh mặc định (fallbackUrl).
class ProductGallery extends ConsumerStatefulWidget {
  const ProductGallery({super.key, required this.productId, this.fallbackUrl});
  final int productId;
  final String? fallbackUrl;

  @override
  ConsumerState<ProductGallery> createState() => _ProductGalleryState();
}

class _ProductGalleryState extends ConsumerState<ProductGallery> {
  List<String> _urls = const [];
  final _controller = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final urls = await ref.read(memberApiProvider).productImages(widget.productId);
      if (mounted && urls.isNotEmpty) setState(() => _urls = urls);
    } catch (_) {
      // lỗi tải gallery → giữ fallback, không chặn màn hình
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<String> get _effective {
    if (_urls.isNotEmpty) return _urls;
    final f = widget.fallbackUrl;
    return (f != null && f.isNotEmpty) ? [f] : const [];
  }

  @override
  Widget build(BuildContext context) {
    final urls = _effective;
    if (urls.isEmpty) {
      return const SizedBox(height: 220, child: Icon(Icons.inventory_2_outlined, size: 96, color: Colors.grey));
    }
    return Column(
      children: [
        SizedBox(
          height: 260,
          child: PageView.builder(
            controller: _controller,
            onPageChanged: (i) => setState(() => _page = i),
            itemCount: urls.length,
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => _FullScreenGallery(urls: urls, initialIndex: i)),
              ),
              child: CachedNetworkImage(
                imageUrl: urls[i],
                fit: BoxFit.contain,
                placeholder: (_, __) => const Center(child: CircularProgressIndicator()),
                errorWidget: (_, __, ___) => const Icon(Icons.broken_image, size: 64),
              ),
            ),
          ),
        ),
        if (urls.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                urls.length,
                (i) => Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == _page ? Colors.blue : Colors.grey.shade400,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Xem ảnh toàn màn hình + phóng to (BRD PDP-02).
class _FullScreenGallery extends StatelessWidget {
  const _FullScreenGallery({required this.urls, required this.initialIndex});
  final List<String> urls;
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, elevation: 0),
      body: PhotoViewGallery.builder(
        itemCount: urls.length,
        pageController: PageController(initialPage: initialIndex),
        backgroundDecoration: const BoxDecoration(color: Colors.black),
        builder: (_, i) => PhotoViewGalleryPageOptions(
          imageProvider: CachedNetworkImageProvider(urls[i]),
          minScale: PhotoViewComputedScale.contained,
          maxScale: PhotoViewComputedScale.covered * 3,
        ),
        loadingBuilder: (_, __) => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}
