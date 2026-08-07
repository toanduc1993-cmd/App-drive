import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// Banner do admin cấu hình (`bt.member.banner/active_banners`), đã sắp theo thứ tự hiển thị.
/// Lỗi mạng / chưa cấu hình ⇒ rỗng: các màn dùng nó vẫn chạy bình thường với nền gradient.
/// Cache ở tầng provider nên Trang chủ và Tài khoản dùng chung một lần gọi API.
final bannersProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  try {
    return await ref.read(memberApiProvider).banners();
  } catch (_) {
    return const <Map<String, dynamic>>[];
  }
});

/// Ảnh nền mờ ở đầu trang (Trang chủ + Tài khoản) — admin đặt vị trí [position] cho banner.
class HeaderBanner {
  const HeaderBanner({required this.imageUrl, required this.blurSigma, required this.overlayOpacity});

  final String imageUrl;

  /// Độ mờ Gaussian (backend đã kẹp 0..30).
  final double blurSigma;

  /// Độ đậm lớp gradient xanh phủ lên ảnh, 0..1 (backend lưu theo %).
  final double overlayOpacity;

  /// Giá trị `bt_member_banner.position` dành cho ảnh nền đầu trang.
  static const position = 'home_header';

  static bool matches(Map<String, dynamic> b) => (b['position'] ?? '').toString() == position;

  factory HeaderBanner.fromApi(Map<String, dynamic> b) => HeaderBanner(
        imageUrl: (b['image_url'] ?? '').toString(),
        blurSigma: (b['blur_sigma'] as num?)?.toDouble() ?? 6,
        overlayOpacity: ((b['overlay_opacity'] as num?)?.toDouble() ?? 55) / 100,
      );
}

/// Ảnh nền đầu trang: bản ghi [HeaderBanner.position] đầu tiên (API sắp theo sort_order giảm dần).
/// null ⇒ header giữ nguyên nền gradient xanh.
final headerBannerProvider = Provider<HeaderBanner?>((ref) {
  for (final b in ref.watch(bannersProvider).valueOrNull ?? const <Map<String, dynamic>>[]) {
    if (HeaderBanner.matches(b)) {
      final h = HeaderBanner.fromApi(b);
      return h.imageUrl.isEmpty ? null : h;
    }
  }
  return null;
});

/// Banner cho băng carousel giữa Trang chủ — trừ banner đã dùng làm ảnh nền đầu trang.
final carouselBannersProvider = Provider<List<Map<String, dynamic>>>((ref) {
  final all = ref.watch(bannersProvider).valueOrNull ?? const <Map<String, dynamic>>[];
  return all.where((b) => !HeaderBanner.matches(b)).toList();
});
