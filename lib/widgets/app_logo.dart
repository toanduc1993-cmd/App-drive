import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Logo app tài xế XECA — chữ "XC" + "driver" nhỏ bên dưới, trắng trên nền xanh bo tròn (khớp icon app).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 64, this.radius});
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'XC',
            style: AppTheme.sora(size: size * 0.36, weight: FontWeight.w800, color: Colors.white, height: 1),
          ),
          SizedBox(height: size * 0.02),
          Text(
            'driver',
            style: AppTheme.sora(size: size * 0.13, weight: FontWeight.w600, color: Colors.white, height: 1)
                .copyWith(letterSpacing: size * 0.01),
          ),
        ],
      ),
    );
  }
}
