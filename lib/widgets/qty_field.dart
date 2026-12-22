import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Ô số có nút − / + lớn hai bên (1.1.2+10): chỉ nhận số; để trống = giữ số tham chiếu (hiện mờ trong ô).
class QtyField extends StatelessWidget {
  const QtyField({
    super.key, required this.id, required this.controller, required this.refText, required this.allowDecimal,
    required this.onChanged, required this.onMinus, required this.onPlus, this.error = false, this.unit,
  });
  final String id;
  final TextEditingController controller;
  /// Số tham chiếu — hiện mờ khi ô để trống.
  final String refText;
  final bool allowDecimal;
  final ValueChanged<String> onChanged;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final bool error;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: error ? AppColors.red : AppColors.inputBorder, width: error ? 2 : 1),
    );
    return Row(children: [
      _btn(Key('qty-minus-$id'), Icons.remove, 'Bớt 1', onMinus),
      const SizedBox(width: 8),
      Expanded(
        child: TextField(
          key: Key('qty-$id'),
          controller: controller,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.numberWithOptions(decimal: allowDecimal),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(allowDecimal ? r'[0-9.,]' : r'[0-9]'))],
          style: AppTheme.sora(size: 22, weight: FontWeight.w800),
          decoration: InputDecoration(
            hintText: refText,
            hintStyle: AppTheme.sora(size: 22, weight: FontWeight.w800, color: AppColors.muted),
            suffixText: unit,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            enabledBorder: border,
            focusedBorder: border.copyWith(borderSide: BorderSide(color: error ? AppColors.red : AppColors.brand, width: 2)),
          ),
          onChanged: onChanged,
        ),
      ),
      const SizedBox(width: 8),
      _btn(Key('qty-plus-$id'), Icons.add, 'Thêm 1', onPlus),
    ]);
  }

  Widget _btn(Key key, IconData icon, String tip, VoidCallback? onTap) => SizedBox(
        width: 56,
        height: 56,
        child: IconButton.filledTonal(key: key, tooltip: tip, iconSize: 28, icon: Icon(icon), onPressed: onTap),
      );
}
