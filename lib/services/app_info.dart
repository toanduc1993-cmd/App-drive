import 'package:package_info_plus/package_info_plus.dart';

/// Thông tin phiên bản app (đọc từ bản đã cài — luôn khớp pubspec, không sợ lệch).
/// Nạp 1 lần lúc khởi động (bootstrap) để UI dùng đồng bộ, không phải FutureBuilder khắp nơi.
class AppInfo {
  AppInfo._();

  static String version = '';     // vd "0.1.0"
  static String buildNumber = ''; // vd "1"
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final info = await PackageInfo.fromPlatform();
      version = info.version;
      buildNumber = info.buildNumber;
      _loaded = true;
    } catch (_) {
      // Không đọc được (hiếm) → để rỗng, UI tự ẩn phần phiên bản.
    }
  }

  /// Build number dạng số để so sánh phiên bản (0 nếu chưa nạp được).
  static int get build => int.tryParse(buildNumber) ?? 0;

  /// Nhãn hiển thị: "0.1.0 (1)". Rỗng nếu chưa nạp được.
  static String get label {
    if (version.isEmpty) return '';
    return buildNumber.isEmpty ? version : '$version ($buildNumber)';
  }
}
