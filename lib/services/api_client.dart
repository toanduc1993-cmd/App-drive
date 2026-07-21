import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import 'app_info.dart';
import 'device_info_service.dart';
import 'session_manager.dart';
import 'token_storage.dart';

/// Lỗi API v2 (envelope `{data, error, meta}` — error != null).
class ApiException implements Exception {
  final String code;
  final String message;
  ApiException(this.code, this.message);
  @override
  String toString() => message;
}

/// Dịch mã lỗi / thông điệp tiếng Anh của BE sang tiếng Việt cho người dùng cuối.
String _viMessage(String code, String rawMessage) {
  final m = rawMessage.toLowerCase();
  switch (code) {
    case 'UNAUTHENTICATED':
    case 'LOGIN_FAILED':
      return 'Sai số điện thoại hoặc mật khẩu';
    case 'INVALID_REQUEST':
      return 'Yêu cầu không hợp lệ';
    case 'NO_REFRESH_TOKEN':
    case 'REFRESH_REJECTED':
      return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    case 'PAYLOAD_TOO_LARGE':
      return 'Dữ liệu gửi lên quá lớn';
    case 'BAD_RESPONSE':
      return 'Máy chủ phản hồi không hợp lệ';
  }
  if (m.contains('invalid credential') || m.contains('unauthenticated')) {
    return 'Sai số điện thoại hoặc mật khẩu';
  }
  // Message do model tự ném (đã tiếng Việt) → giữ nguyên.
  return rawMessage;
}

/// HTTP client cho API **v2**: gắn Bearer, refresh token single-flight, [execute]
/// gọi model-method, và LOG đầy đủ request/response ở môi trường dev/debug.
class ApiClient {
  static final http.Client _client = http.Client();
  static Future<void>? _refreshing;

  static bool get _shouldLog => kDebugMode || AppConfig.instance.isDev;

  /// Header nhận diện phiên bản app — gắn vào MỌI request để server thống kê được
  /// phân bố phiên bản và có thể chặn bản cũ ngay ở tầng middleware sau này.
  /// Bỏ qua giá trị rỗng để không gửi header vô nghĩa.
  static Map<String, String> get _appHeaders {
    final h = <String, String>{'X-App-Client': 'btnet-member'};
    if (AppInfo.version.isNotEmpty) h['X-App-Version'] = AppInfo.version;
    if (AppInfo.buildNumber.isNotEmpty) h['X-App-Build'] = AppInfo.buildNumber;
    h['X-App-Platform'] = defaultTargetPlatform.name; // android / iOS / ...
    h['X-App-Env'] = AppConfig.instance.environment.name; // dev / staging / prod
    return h;
  }

  /// Header chuẩn cho request JSON (kèm nhận diện phiên bản).
  static Map<String, String> _headers({String? token}) => {
        'Content-Type': 'application/json',
        ..._appHeaders,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  // ---- Token lifecycle ----

  static Future<void> _ensureValidToken() async {
    if (!await TokenStorage.isTokenExpired()) return;
    final inflight = _refreshing;
    if (inflight != null) return inflight;
    final future = _doRefresh();
    _refreshing = future;
    try {
      await future;
    } finally {
      _refreshing = null;
    }
  }

  static Future<void> _doRefresh() async {
    final refreshToken = await TokenStorage.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      await SessionManager.forceLogout();
      throw ApiException('NO_REFRESH_TOKEN', _viMessage('NO_REFRESH_TOKEN', ''));
    }
    final url = Uri.parse('${AppConfig.instance.baseUrl}/refresh-token');
    final device = await DeviceInfoService.getDeviceId();
    final body = jsonEncode({'refreshToken': refreshToken, 'device': device});
    _logRequest('POST', url, body: '{"refreshToken":"***","device":"$device"}');
    final response = await _client.post(url, headers: _headers(), body: body);
    _logResponse('POST', url, response);
    if (response.statusCode == 200) {
      final data = _unwrap(response);
      await TokenStorage.saveTokens(
        token: data['token'] ?? '',
        refreshToken: data['refreshToken'] ?? '',
        exp: data['exp'] ?? 0,
      );
      return;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      await SessionManager.forceLogout();
      throw ApiException('REFRESH_REJECTED', _viMessage('REFRESH_REJECTED', ''));
    }
    throw ApiException('REFRESH_TEMP', 'Máy chủ tạm thời lỗi (${response.statusCode})');
  }

  // ---- Envelope ----

  /// Bóc `{data, error, meta}` của v2. error != null → ném [ApiException] (message tiếng Việt).
  static dynamic _unwrap(http.Response response) {
    dynamic body;
    try {
      body = jsonDecode(response.body);
    } catch (_) {
      throw ApiException('BAD_RESPONSE', _viMessage('BAD_RESPONSE', ''));
    }
    if (body is Map && body['error'] != null) {
      final err = body['error'];
      final code = '${err['code'] ?? 'ERROR'}';
      final raw = '${err['message'] ?? 'Có lỗi xảy ra'}';
      throw ApiException(code, _viMessage(code, raw));
    }
    if (body is Map && body.containsKey('data')) return body['data'];
    return body; // phòng khi endpoint chưa bọc envelope
  }

  // ---- Public API ----

  /// Đăng nhập (skip auth). Trả `{token, refreshToken, exp}`.
  static Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    final url = Uri.parse('${AppConfig.instance.baseUrl}/login');
    final device = await DeviceInfoService.getDeviceId();
    final body = jsonEncode({'username': username, 'password': password, 'device': device});
    _logRequest('POST', url, body: '{"username":"$username","password":"***","device":"$device"}');
    final response = await _client.post(url, headers: _headers(), body: body);
    _logResponse('POST', url, response);
    if (response.statusCode != 200) {
      // Bóc envelope để lấy message lỗi tiếng Việt; nếu không phải envelope thì báo chung.
      _unwrap(response); // ném ApiException
      throw ApiException('LOGIN_FAILED', _viMessage('LOGIN_FAILED', ''));
    }
    return Map<String, dynamic>.from(_unwrap(response) as Map);
  }

  /// Gọi model-method: `POST /api/v2/{model}/{method}` với body = danh sách tham số vị trí.
  static Future<dynamic> execute(String model, String method, {List<dynamic> args = const []}) async {
    await _ensureValidToken();
    final token = await TokenStorage.getToken();
    final url = Uri.parse('${AppConfig.instance.baseUrl}/$model/$method');
    final body = jsonEncode(args);
    final headers = _headers(token: token);
    _logRequest('POST', url, headers: headers, body: body);
    try {
      final response = await _client.post(url, headers: headers, body: body);
      _logResponse('POST', url, response);
      return _unwrap(response);
    } catch (e) {
      _logError('POST', url, e);
      rethrow;
    }
  }

  // ---- Logging (chỉ dev/debug) ----

  static void _logRequest(String method, Uri url, {Map<String, String>? headers, String? body}) {
    if (!_shouldLog) return;
    final b = StringBuffer()
      ..writeln('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
      ..writeln('📤 $method $url');
    if (headers != null && headers.isNotEmpty) {
      headers.forEach((k, v) => b.writeln('   $k: ${k == 'Authorization' ? 'Bearer ***' : v}'));
    }
    if (body != null) b.writeln('   body: $body');
    debugPrint(b.toString());
  }

  static void _logResponse(String method, Uri url, http.Response response) {
    if (!_shouldLog) return;
    const maxLen = 4000;
    final raw = response.body;
    final shown = raw.length > maxLen ? '${raw.substring(0, maxLen)}… (cắt ${raw.length - maxLen})' : raw;
    debugPrint('📥 ${response.statusCode} $method $url\n   $shown\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
  }

  static void _logError(String method, Uri url, Object error) {
    if (!_shouldLog) return;
    debugPrint('❌ $method $url\n   $error');
  }
}
