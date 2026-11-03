import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Environment { dev, staging, prod }

/// Cấu hình môi trường app tài xế XECA Kho vận. API **v2** (`/api/v2`, envelope `{data, error, meta}`).
/// Release khoá cứng prod (không lối lọt lab). URL từng môi trường truyền lúc build bằng
/// `--dart-define=PROD_BASE_URL=... / STAGING_BASE_URL=... / DEV_BASE_URL=...`.
class AppConfig {
  final String baseUrl;
  final Environment environment;

  static late AppConfig _instance;
  static AppConfig get instance => _instance;

  static const String _envPrefKey = 'env_override';

  AppConfig._({required this.baseUrl, required this.environment});

  static void init({required Environment env}) {
    // Mặc định LAB = máy dev chạy XECA Kho vận cổng 3413, nhìn từ emulator Android (10.0.2.2).
    // STAGING/PROD: domain dự kiến — ĐỔI bằng --dart-define khi có domain chính thức.
    const devBaseUrl = String.fromEnvironment('DEV_BASE_URL', defaultValue: 'http://10.0.2.2:3413/api/v2');
    const stagingBaseUrl = String.fromEnvironment('STAGING_BASE_URL', defaultValue: 'https://xeca-khovan.lab.liberico.com.vn/api/v2');
    const prodBaseUrl = String.fromEnvironment('PROD_BASE_URL', defaultValue: 'https://khovan.xeca.vn/api/v2');
    switch (env) {
      case Environment.dev:
        _instance = AppConfig._(baseUrl: devBaseUrl, environment: env);
      case Environment.staging:
        _instance = AppConfig._(baseUrl: stagingBaseUrl, environment: env);
      case Environment.prod:
        _instance = AppConfig._(baseUrl: prodBaseUrl, environment: env);
    }
  }

  /// Release luôn prod; debug/profile đọc lựa chọn đã lưu (mặc định prod).
  static Environment resolveStartupEnv({required bool allowOverride, Environment? saved}) {
    if (!allowOverride) return Environment.prod;
    return saved ?? Environment.prod;
  }

  static Future<void> initFromStartup() async {
    final allowOverride = !kReleaseMode;
    final saved = allowOverride ? await _readSavedEnv() : null;
    init(env: resolveStartupEnv(allowOverride: allowOverride, saved: saved));
  }

  static Future<void> switchEnvironment(Environment env) async {
    if (kReleaseMode) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_envPrefKey, env.name);
    init(env: env);
  }

  static Future<Environment?> _readSavedEnv() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_envPrefKey);
    if (name == null) return null;
    for (final e in Environment.values) {
      if (e.name == name) return e;
    }
    return null;
  }

  String get environmentLabel => switch (environment) {
        Environment.dev => 'LAB',
        Environment.staging => 'STAGING',
        Environment.prod => 'PROD',
      };

  bool get canSwitchEnvironment => !kReleaseMode;

  /// Nhiều tài khoản trên 1 máy (SPEC app tài xế §4.6): bật ở LAB/STAGING; PROD chỉ khi build
  /// `--dart-define=MULTI_ACCOUNT=true`.
  bool get multiAccountEnabled => !isProd || const bool.fromEnvironment('MULTI_ACCOUNT');
  bool get isDev => environment == Environment.dev;
  bool get isProd => environment == Environment.prod;

  /// Khoá / thư mục lưu trữ theo môi trường (YCBS-01 §12.2): dữ liệu LAB/STAGING và production không lẫn nhau
  /// — thao tác chờ gửi của LAB không bao giờ gửi lên production. PROD giữ khoá cũ (không phải đăng nhập lại).
  String ns(String key) => isProd ? key : '${environment.name}:$key';
  String get storageDir => isProd ? 'prod' : environment.name;

  /// Host của backend đang kết nối (vd "khovan.xeca.vn").
  /// Dùng để hiển thị ở bản KHÔNG phải production, tránh test nhầm môi trường.
  String get apiHost {
    try {
      return Uri.parse(baseUrl).host;
    } catch (_) {
      return '';
    }
  }

  /// Nhãn ngắn cho badge môi trường, vd "LAB · 10.0.2.2".
  String get environmentBadge => apiHost.isEmpty ? environmentLabel : '$environmentLabel · $apiHost';
}
