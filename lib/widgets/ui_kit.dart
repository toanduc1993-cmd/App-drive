import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Card trắng bo tròn + shadow navy nhạt (chuẩn prototype).
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 16, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: AppShadow.card,
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(borderRadius: BorderRadius.circular(radius), onTap: onTap, child: card),
    );
  }
}

/// Header gradient xanh bo góc dưới (Trang chủ / Tài khoản).
/// Có thể cấu hình ảnh nền mờ (`backgroundImageUrl`): ảnh được blur + phủ
/// gradient xanh nên chữ/icon trắng luôn đọc được. Không cấu hình ⇒ gradient như cũ.
class GradientHeader extends StatelessWidget {
  const GradientHeader({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 44),
    this.backgroundImageUrl,
    this.blurSigma,
    this.overlayOpacity,
  });
  final Widget child;
  final EdgeInsets padding;

  /// URL ảnh nền do admin cấu hình. Rỗng/null ⇒ giữ nền gradient xanh.
  final String? backgroundImageUrl;

  /// Độ mờ của ảnh nền (sigma của Gaussian blur). null ⇒ [_defaultBlur].
  final double? blurSigma;

  /// Độ đậm lớp phủ gradient xanh lên ảnh (0–1) — càng cao chữ càng rõ. null ⇒ [_defaultOverlay].
  final double? overlayOpacity;

  static const _defaultBlur = 6.0;
  static const _defaultOverlay = 0.55;

  static const _radius = BorderRadius.vertical(bottom: Radius.circular(28));

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: padding,
      child: SafeArea(bottom: false, child: DefaultTextStyle(style: AppTheme.manrope(color: Colors.white), child: child)),
    );
    final url = backgroundImageUrl ?? '';
    if (url.isEmpty) {
      return Container(
        width: double.infinity,
        decoration: const BoxDecoration(gradient: AppGradients.header, borderRadius: _radius),
        child: content,
      );
    }
    // Kẹp biên tại chỗ dùng: giá trị lạ từ API không được làm crash assertion của Flutter.
    final sigma = (blurSigma ?? _defaultBlur).clamp(0.0, 30.0);
    final alpha = (overlayOpacity ?? _defaultOverlay).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: _radius,
      child: Container(
        width: double.infinity,
        // Gradient nằm dưới ảnh: ảnh lỗi/đang tải vẫn ra nền xanh, không nhấp nháy trắng.
        decoration: const BoxDecoration(gradient: AppGradients.header),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => const SizedBox.shrink(),
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF1259A6).withValues(alpha: alpha),
                      const Color(0xFF0E4380).withValues(alpha: alpha),
                    ],
                  ),
                ),
              ),
            ),
            content,
          ],
        ),
      ),
    );
  }
}

/// Header trắng + nút back + tiêu đề (cho màn con push).
class SubHeader extends StatelessWidget implements PreferredSizeWidget {
  const SubHeader({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFEEF1F5)))),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Row(
            children: [
              Material(
                color: AppColors.tintGrey,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: const SizedBox(width: 44, height: 44, child: Icon(Icons.chevron_left, color: AppColors.ink)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: AppTheme.sora(size: 20, weight: FontWeight.w800))),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Badge trạng thái (pastel).
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final s = orderStatusStyle(text);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(9)),
      child: Text(text, style: AppTheme.manrope(size: 12.5, weight: FontWeight.w700, color: s.fg)),
    );
  }
}

/// Ô icon vuông bo tròn nền pastel (menu / list row).
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, required this.color, required this.bg, this.size = 44, this.iconSize = 22});
  final IconData icon;
  final Color color;
  final Color bg;
  final double size;
  final double iconSize;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.28)),
      child: Icon(icon, color: color, size: iconSize),
    );
  }
}

/// Ô menu lưới ở Trang chủ.
class MenuGridItem extends StatelessWidget {
  const MenuGridItem({super.key, required this.icon, required this.label, required this.color, required this.bg, this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final Color bg;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(icon: icon, color: color, bg: bg, size: 52, iconSize: 24),
          const SizedBox(height: 8),
          Text(label, textAlign: TextAlign.center, style: AppTheme.manrope(size: 12.5, weight: FontWeight.w600, color: AppColors.ink)),
        ],
      ),
    );
  }
}

/// Bộ tăng/giảm số lượng (nền xám bo tròn).
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.qty, required this.onDec, required this.onInc});
  final int qty;
  final VoidCallback onDec;
  final VoidCallback onInc;
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AppColors.tintGrey, borderRadius: BorderRadius.circular(11)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _btn(Icons.remove, onDec),
          SizedBox(width: 34, child: Text('$qty', textAlign: TextAlign.center, style: AppTheme.sora(size: 16, weight: FontWeight.w800))),
          _btn(Icons.add, onInc),
        ],
      ),
    );
  }

  Widget _btn(IconData i, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: SizedBox(width: 38, height: 38, child: Icon(i, size: 18, color: AppColors.ink)),
      );
}

/// Ảnh sản phẩm vuông (bo tròn) + placeholder pastel khi thiếu ảnh.
class ProductThumb extends StatelessWidget {
  const ProductThumb({super.key, required this.url, required this.fallbackText, this.size = 88});
  final String? url;
  final String fallbackText;
  final double size;
  @override
  Widget build(BuildContext context) {
    return ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: size, height: size, child: _inner(context)));
  }

  Widget _inner(BuildContext context) {
    if (url == null || url!.isEmpty) return _ph();
    // CachedNetworkImage: cache đĩa → mở lại app không tải lại ảnh danh mục.
    // memCacheWidth: giải nén ĐÚNG cỡ ô hiển thị thay vì full 1200px — ô 88px chỉ tốn ~1/200 RAM.
    // KHÔNG đặt maxWidthDiskCache: cache đĩa dùng chung theo URL, thu nhỏ ở đây sẽ làm
    // gallery chi tiết SP nhận bản mờ.
    final target = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return CachedNetworkImage(
      imageUrl: url!,
      fit: BoxFit.cover,
      memCacheWidth: target,
      memCacheHeight: target,
      placeholder: (_, __) => _ph(),
      errorWidget: (_, __, ___) => _ph(),
    );
  }

  Widget _ph() => Container(
        color: AppColors.tintBlue,
        alignment: Alignment.center,
        child: Text(
          fallbackText.isNotEmpty ? fallbackText.substring(0, fallbackText.length.clamp(0, 2)).toUpperCase() : 'SP',
          style: AppTheme.sora(size: size * 0.3, weight: FontWeight.w800, color: AppColors.brand),
        ),
      );
}
