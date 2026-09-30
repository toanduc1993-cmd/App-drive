import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design system app tài xế XECA (kế thừa bộ BTNET Member).
/// Manrope (body) + Sora (tiêu đề/giá). Nền warm off-white, card bo tròn + shadow navy nhạt.
class AppColors {
  static const brand = Color(0xFF1259A6); // xanh BTNET
  static const brandDark = Color(0xFF0E4380);
  static const ink = Color(0xFF12233B); // text chính (navy đậm)
  static const inkSoft = Color(0xFF3A4A5E);
  static const secondary = Color(0xFF5B6B7F);
  static const muted = Color(0xFF8A97A8);
  static const bg = Color(0xFFFAF9F5); // nền trang
  static const line = Color(0xFFE6EAF0); // viền/divider
  static const inputBorder = Color(0xFFD8E0EC);

  // Semantic
  static const green = Color(0xFF1E9E5A);
  static const amber = Color(0xFFE4920B);
  static const red = Color(0xFFD64545);
  static const purple = Color(0xFF7C5CD6);

  // Pastel tint (nền badge / icon-box)
  static const tintBlue = Color(0xFFE9F1FB);
  static const tintGreen = Color(0xFFE7F6EE);
  static const tintAmber = Color(0xFFFEF3DD);
  static const tintPurple = Color(0xFFEEE9FB);
  static const tintRed = Color(0xFFFDECEC);
  static const tintGrey = Color(0xFFF1F4F9);
}

class AppShadow {
  static const card = [
    BoxShadow(color: Color(0x0D122850), blurRadius: 8, offset: Offset(0, 2)), // rgba(18,40,80,.05)
  ];
  static const raised = [
    BoxShadow(color: Color(0x1A122850), blurRadius: 24, offset: Offset(0, 8)), // .1
  ];
}

class AppGradients {
  static const header = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1259A6), Color(0xFF0E4380)],
  );
  static const hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1668C0), Color(0xFF0E4380)],
  );
}

/// Style badge trạng thái yêu cầu vận chuyển theo text (màu chữ + nền pastel).
({Color fg, Color bg}) orderStatusStyle(String status) {
  final s = status.toLowerCase();
  if (s.contains('hủy') || s.contains('huỷ') || s.contains('từ chối') || s.contains('trả về')) {
    return (fg: AppColors.red, bg: AppColors.tintRed);
  }
  if (s.contains('hoàn tất') || s.contains('đã nhập kho') || s.contains('lưu biên bản')) {
    return (fg: AppColors.green, bg: AppColors.tintGreen);
  }
  if (s.contains('đang') || s.contains('giao')) return (fg: AppColors.amber, bg: AppColors.tintAmber);
  if (s.contains('chờ')) return (fg: AppColors.purple, bg: AppColors.tintPurple);
  return (fg: AppColors.brand, bg: AppColors.tintBlue);
}

class AppTheme {
  static const radius = 16.0;
  static const radiusCard = 16.0;

  /// Text theme: base Manrope; tiêu đề/giá dùng [sora].
  static TextStyle sora({double size = 16, FontWeight weight = FontWeight.w800, Color? color, double height = 1.2}) =>
      GoogleFonts.sora(fontSize: size, fontWeight: weight, color: color ?? AppColors.ink, height: height);

  static TextStyle manrope({double size = 15, FontWeight weight = FontWeight.w400, Color? color, double? height}) =>
      GoogleFonts.manrope(fontSize: size, fontWeight: weight, color: color ?? AppColors.ink, height: height);

  static ThemeData build() {
    final base = ThemeData(useMaterial3: true);
    final textTheme = GoogleFonts.manropeTextTheme(base.textTheme).apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.brand,
        primary: AppColors.brand,
        surface: Colors.white,
      ),
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: AppColors.ink,
        titleTextStyle: sora(size: 19, weight: FontWeight.w800),
        iconTheme: const IconThemeData(color: AppColors.ink),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusCard)),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: manrope(size: 15, color: AppColors.muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: AppColors.inputBorder, width: 1.6),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: AppColors.inputBorder, width: 1.6),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: AppColors.brand, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brand,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          textStyle: sora(size: 16, weight: FontWeight.w700, color: Colors.white),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.brand,
          minimumSize: const Size.fromHeight(54),
          side: const BorderSide(color: AppColors.inputBorder, width: 1.6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          textStyle: sora(size: 16, weight: FontWeight.w700),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: AppColors.tintBlue,
        elevation: 0,
        height: 66,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? AppColors.brand : AppColors.muted,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => GoogleFonts.manrope(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: s.contains(WidgetState.selected) ? AppColors.brand : AppColors.muted,
            )),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: manrope(size: 14, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Badge tint theo semantic (nền pastel + chữ đậm).
class TintBadge extends StatelessWidget {
  const TintBadge({super.key, required this.text, required this.bg, required this.fg});
  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: AppTheme.manrope(size: 12, weight: FontWeight.w700, color: fg)),
    );
  }
}
