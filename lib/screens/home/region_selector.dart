import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/region_provider.dart';
import '../../theme/app_theme.dart';

/// Chip đổi khu vực đang xem (ACC-09). [light] = biến thể trắng cho header gradient.
class RegionSelector extends ConsumerWidget {
  const RegionSelector({super.key, this.light = false});
  final bool light;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(regionProvider);
    final current = state.current;
    if (current == null) return const SizedBox.shrink();
    final fg = light ? Colors.white : AppColors.ink;
    return PopupMenuButton<int>(
      tooltip: 'Đổi khu vực',
      onSelected: (id) async {
        if (id == current.id) return;
        try {
          await ref.read(regionProvider.notifier).select(id);
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
          }
        }
      },
      itemBuilder: (_) => state.regions.map((r) => PopupMenuItem<int>(value: r.id, child: Text(r.name))).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: light ? Colors.white24 : AppColors.tintBlue,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.location_on_outlined, size: 16, color: fg),
            const SizedBox(width: 5),
            // Flexible + ellipsis: tên khu vực dài không làm tràn hàng (RenderFlex overflow).
            // Bỏ tiền tố "Khu vực:" — icon ghim đã thể hiện, nhường chỗ cho tên hiển thị đủ.
            Flexible(
              child: Text(
                current.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.manrope(size: 13.5, weight: FontWeight.w600, color: fg),
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: fg),
          ],
        ),
      ),
    );
  }
}
