import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Logo BTNET — chữ "BT" trắng trên nền xanh bo tròn (theo prototype).
class BtLogo extends StatelessWidget {
  const BtLogo({super.key, this.size = 64, this.radius});
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.brand, AppColors.brandDark],
        ),
        borderRadius: BorderRadius.circular(radius ?? size * 0.28),
        boxShadow: const [BoxShadow(color: Color(0x331259A6), blurRadius: 16, offset: Offset(0, 6))],
      ),
      alignment: Alignment.center,
      child: Text(
        'BT',
        style: AppTheme.sora(size: size * 0.42, weight: FontWeight.w800, color: Colors.white),
      ),
    );
  }
}

/// Logo + tên app (dạng hàng ngang) cho header/login.
class BtWordmark extends StatelessWidget {
  const BtWordmark({super.key, this.logoSize = 44, this.showSub = true});
  final double logoSize;
  final bool showSub;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BtLogo(size: logoSize),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('BTNET', style: AppTheme.sora(size: 20, weight: FontWeight.w800)),
            if (showSub)
              Text('Member', style: AppTheme.manrope(size: 13, weight: FontWeight.w600, color: AppColors.secondary)),
          ],
        ),
      ],
    );
  }
}
