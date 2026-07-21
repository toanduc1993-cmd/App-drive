import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Environment { dev, staging, prod }

/// Cấu hình môi trường App Member. API dùng **v2** (`/api/v2`, envelope
/// `{data, error, meta}`). Release khoá cứng prod (không lối lọt lab).
class AppConfig {
  final String baseUrl;
  final Environment environment;

  static late AppConfig _instance;
  static AppConfig get instance => _instance;

  static const String _envPrefKey = 'env_override';

  AppConfig._({required this.baseUrl, required this.environment});

  static void init({required Environment env}) {
    const devBaseUrl = String.fromEnvironment(
      'DEV_BASE_URL',
      defaultValue: 'http://lilog1.lab.liberico.com.vn/api/v2',
    );
    switch (env) {
      case Environment.dev:
        _instance = AppConfig._(baseUrl: devBaseUrl, environment: env);
      case Environment.staging:
        _instance = AppConfig._(baseUrl: 'https://lilog-test.ipcoms.com.vn/api/v2', environment: env);
      case Environment.prod:
        _instance = AppConfig._(baseUrl: 'https://app.liberico.vn/api/v2', environment: env);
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
  bool get isDev => environment == Environment.dev;
  bool get isProd => environment == Environment.prod;

  /// Host của backend đang kết nối (vd "lilog1.lab.liberico.com.vn").
  /// Dùng để hiển thị ở bản KHÔNG phải production, tránh test nhầm môi trường.
  String get apiHost {
    try {
      return Uri.parse(baseUrl).host;
    } catch (_) {
      return '';
    }
  }

  /// Nhãn ngắn cho badge môi trường, vd "LAB · lilog1.lab.liberico.com.vn".
  String get environmentBadge => apiHost.isEmpty ? environmentLabel : '$environmentLabel · $apiHost';
}
