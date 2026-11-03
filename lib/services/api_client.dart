import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import 'app_info.dart';
import 'device_info_service.dart';
import 'net_monitor.dart';
import 'session_manager.dart';
import 'token_storage.dart';

/// Lỗi API v2 (envelope `{data, error, meta}` — error != null).
/// [details]: lý do cụ thể server trả (vd guard của XECA: "Thiếu ảnh", "Dòng SP01 lệch phải có lý do").
class ApiException implements Exception {
  final String code;
  final String message;
  final List<String> details;
  ApiException(this.code, this.message, [this.details = const []]);
  @override
  String toString() => details.isEmpty ? message : '$message\n${details.map((d) => '• $d').join('\n')}';
}

/// Bóc lỗi envelope v2 thành [ApiException]. Lỗi nghiệp vụ XECA đến dạng
/// `{code: 'EXECUTE_ERROR', message: 'VALIDATION', details: [...]}` → lấy mã ở message.
ApiException parseApiError(Map err) {
  var code = '${err['code'] ?? 'ERROR'}';
  final raw = '${err['message'] ?? 'Có lỗi xảy ra'}';
  if (code == 'EXECUTE_ERROR' && RegExp(r'^[A-Z_]+$').hasMatch(raw)) code = raw;
  final details = (err['details'] is List) ? (err['details'] as List).map((e) => '$e').toList() : <String>[];
  return ApiException(code, viMessage(code, raw), details);
}

/// Dịch mã lỗi / thông điệp tiếng Anh của BE sang tiếng Việt cho người dùng cuối.
String viMessage(String code, String rawMessage) {
  final m = rawMessage.toLowerCase();
  switch (code) {
    case 'UNAUTHENTICATED':
    case 'LOGIN_FAILED':
      return 'Sai tên đăng nhập hoặc mật khẩu';
    case 'VALIDATION':
      return 'Chưa đủ thông tin theo quy trình';
    case 'INVALID_TRANSITION':
      return 'Yêu cầu đã chuyển sang bước khác';
    case 'FORBIDDEN_ROLE':
      return 'Bạn không phải người được giao việc này';
    case 'VERSION_CONFLICT':
      return 'Yêu cầu vừa được cập nhật, đang tải lại';
    case 'NOT_FOUND':
      return 'Không tìm thấy yêu cầu (hoặc bạn không còn được giao)';
    case 'OP_ID_REUSED':
      return 'Thao tác bị trùng, vui lòng thử lại';
    case 'INVALID_REQUEST':
      return 'Yêu cầu không hợp lệ';
    case 'NO_REFRESH_TOKEN':
    case 'REFRESH_REJECTED':
      return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    case 'PAYLOAD_TOO_LARGE':
      return 'Dữ liệu gửi lên quá lớn';
    case 'BAD_RESPONSE':
      return 'Máy chủ phản hồi không hợp lệ';
    case 'NO_ACCOUNT':
      return 'Chưa đăng nhập';
    case 'ACCOUNT_SWITCHED':
      return 'Đã chuyển tài khoản';
    case 'NETWORK':
      return 'Không kết nối được máy chủ (mạng yếu hoặc ngoại tuyến)';
    case 'WAITING_COUNTERPART':
      return 'Chờ tài xế XECA đồng bộ yêu cầu bàn giao';
    case 'WAITING_SOURCE':
      return 'Kho BTCOM chưa xuất kho xong (bước 7) — chờ vận hành xử lý, app sẽ tự gửi lại';
    case 'UPGRADE_REQUIRED':
      return rawMessage == code ? 'Ứng dụng cần cập nhật lên bản mới' : rawMessage;
    case 'CONFLICT':
      return 'Trùng nghiệp vụ';
  }
  if (m.contains('invalid credential') || m.contains('unauthenticated')) {
    return 'Sai tên đăng nhập hoặc mật khẩu';
  }
  // Message do model tự ném (đã tiếng Việt) → giữ nguyên.
  return rawMessage;
}

/// HTTP client cho API **v2**: gắn Bearer, refresh token single-flight THEO TÀI KHOẢN, [execute]
/// gọi model-method, và LOG đầy đủ request/response ở môi trường dev/debug.
///
/// Nhiều tài khoản (SPEC app tài xế §4.6): mặc định gọi bằng tài khoản đang dùng; `as:` gọi bằng tài
/// khoản đã lưu khác. Token làm mới luôn ghi vào đúng tài khoản sở hữu.
class ApiClient {
  @visibleForTesting
  static http.Client client = http.Client();
  static final Map<String, Future<void>> _refreshing = {};

  /// Tăng mỗi lần chuyển tài khoản. Request của tài khoản đang dùng mà xong SAU khi chuyển → bỏ kết quả.
  static int _generation = 0;
  static void bumpGeneration() => _generation++;

  /// URD 8.1: quá 10 giây không phản hồi = mạng yếu; ảnh 2 MB quá 30 giây = mạng yếu.
  static const requestTimeout = Duration(seconds: 10);
  static const uploadTimeout = Duration(seconds: 30);

  /// Gửi 1 request, đo thời gian và báo [NetMonitor]. Lỗi mạng/timeout → ApiException('NETWORK').
  static Future<http.Response> _send(Future<http.Response> Function() fn, {Duration timeout = requestTimeout}) async {
    final sw = Stopwatch()..start();
    try {
      final res = await fn().timeout(timeout);
      if (res.statusCode >= 500) {
        NetMonitor.instance.failure();
      } else {
        NetMonitor.instance.success(sw.elapsed);
      }
      return res;
    } on TimeoutException {
      NetMonitor.instance.timeout();
      throw ApiException('NETWORK', viMessage('NETWORK', ''));
    } on SocketException {
      NetMonitor.instance.failure(noConnection: true);
      throw ApiException('NETWORK', viMessage('NETWORK', ''));
    } on http.ClientException {
      NetMonitor.instance.failure(noConnection: true);
      throw ApiException('NETWORK', viMessage('NETWORK', ''));
    } on HandshakeException {
      NetMonitor.instance.failure();
      throw ApiException('NETWORK', viMessage('NETWORK', ''));
    }
  }

  static bool get _shouldLog => kDebugMode || AppConfig.instance.isDev;

  /// Header nhận diện phiên bản app — gắn vào MỌI request để server thống kê được
  /// phân bố phiên bản và có thể chặn bản cũ ngay ở tầng middleware sau này.
  /// Bỏ qua giá trị rỗng để không gửi header vô nghĩa.
  static Map<String, String> get _appHeaders {
    final h = <String, String>{'X-App-Client': 'xeca-driver'};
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

  static Future<void> _ensureValidToken(String account) async {
    if (!await TokenStorage.isTokenExpired(account)) return;
    final inflight = _refreshing[account];
    if (inflight != null) return inflight;
    final future = _doRefresh(account);
    _refreshing[account] = future;
    try {
      await future;
    } finally {
      _refreshing.remove(account);
    }
  }

  /// Phiên của [account] hết hẳn: tài khoản đang dùng → về đăng nhập; tài khoản khác → chỉ xoá token.
  static Future<void> _sessionLost(String account) async {
    if (await TokenStorage.activeUsername() == account) {
      await SessionManager.forceLogout();
    } else {
      await TokenStorage.clearTokens(account);
    }
  }

  static Future<void> _doRefresh(String account) async {
    final refreshToken = (await TokenStorage.tokensOf(account))?.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      await _sessionLost(account);
      throw ApiException('NO_REFRESH_TOKEN', viMessage('NO_REFRESH_TOKEN', ''));
    }
    final url = Uri.parse('${AppConfig.instance.baseUrl}/refresh-token');
    final device = await DeviceInfoService.getDeviceId();
    final body = jsonEncode({'refreshToken': refreshToken, 'device': device});
    _logRequest('POST', url, body: '{"refreshToken":"***","device":"$device"}');
    final response = await _send(() => client.post(url, headers: _headers(), body: body));
    _logResponse('POST', url, response);
    if (response.statusCode == 200) {
      final data = _unwrap(response);
      await TokenStorage.saveTokens(
        account: account,
        token: data['token'] ?? '',
        refreshToken: data['refreshToken'] ?? '',
        exp: data['exp'] ?? 0,
      );
      return;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      await _sessionLost(account);
      throw ApiException('REFRESH_REJECTED', viMessage('REFRESH_REJECTED', ''));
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
      throw ApiException('BAD_RESPONSE', viMessage('BAD_RESPONSE', ''));
    }
    if (body is Map && body['error'] != null) {
      throw parseApiError(body['error'] as Map);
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
    final response = await _send(() => client.post(url, headers: _headers(), body: body));
    _logResponse('POST', url, response);
    if (response.statusCode != 200) {
      // Bóc envelope để lấy message lỗi tiếng Việt; nếu không phải envelope thì báo chung.
      _unwrap(response); // ném ApiException
      throw ApiException('LOGIN_FAILED', viMessage('LOGIN_FAILED', ''));
    }
    return Map<String, dynamic>.from(_unwrap(response) as Map);
  }

  /// Huỷ phiên của [account] trên server (SPEC B3). Không chặn việc gỡ tài khoản khỏi máy:
  /// lỗi mạng chỉ ghi log — refresh token còn lại trên server tự hết hạn sau 30 ngày.
  static Future<void> logout(String account) async {
    final refreshToken = (await TokenStorage.tokensOf(account))?.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) return;
    final url = Uri.parse('${AppConfig.instance.baseUrl}/logout');
    final device = await DeviceInfoService.getDeviceId();
    _logRequest('POST', url, body: '{"refreshToken":"***","device":"$device"}');
    try {
      final response = await client
          .post(url, headers: _headers(), body: jsonEncode({'refreshToken': refreshToken, 'device': device}))
          .timeout(const Duration(seconds: 10));
      _logResponse('POST', url, response);
    } catch (e) {
      _logError('POST', url, e);
      debugPrint('logout($account) không huỷ được phiên trên server: $e');
    }
  }

  /// Tài khoản gọi API: [as] nếu có, không thì tài khoản đang dùng.
  static Future<String> _account(String? as) async {
    final a = as ?? await TokenStorage.activeUsername();
    if (a == null || a.isEmpty) throw ApiException('NO_ACCOUNT', viMessage('NO_ACCOUNT', ''));
    return a;
  }

  /// Gọi bằng tài khoản đang dùng mà người dùng đã chuyển tài khoản trong lúc chờ → bỏ kết quả.
  static void _checkNotSwitched(String? as, int generation) {
    if (as == null && generation != _generation) {
      throw ApiException('ACCOUNT_SWITCHED', viMessage('ACCOUNT_SWITCHED', ''));
    }
  }

  /// Gọi model-method: `POST /api/v2/{model}/{method}` với body = danh sách tham số vị trí.
  /// [as]: gọi bằng tài khoản đã lưu khác (mặc định: tài khoản đang dùng).
  static Future<dynamic> execute(String model, String method, {List<dynamic> args = const [], String? as}) async {
    final generation = _generation;
    final account = await _account(as);
    await _ensureValidToken(account);
    final token = (await TokenStorage.tokensOf(account))?.token;
    final url = Uri.parse('${AppConfig.instance.baseUrl}/$model/$method');
    final body = jsonEncode(args);
    final headers = _headers(token: token);
    _logRequest('POST', url, headers: headers, body: body);
    try {
      final response = await _send(() => client.post(url, headers: headers, body: body));
      _logResponse('POST', url, response);
      _checkNotSwitched(as, generation);
      return _unwrap(response);
    } catch (e) {
      _logError('POST', url, e);
      rethrow;
    }
  }

  /// Tải ảnh lên `POST /api/v2/upload` (multipart, field `files`). Trả danh sách URL.
  /// Server nén ≤1920px; endpoint trả MẢNG `[{url,...}]` (không bọc envelope).
  /// [as]: tải bằng tài khoản đã lưu khác (hàng đợi đồng bộ theo tài khoản, SPEC §4.8).
  static Future<List<String>> upload(List<File> files, {String? as}) async {
    final generation = _generation;
    final account = await _account(as);
    await _ensureValidToken(account);
    final token = (await TokenStorage.tokensOf(account))?.token;
    final url = Uri.parse('${AppConfig.instance.baseUrl}/upload');
    final req = http.MultipartRequest('POST', url)
      ..headers.addAll({..._appHeaders, if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token'});
    for (final f in files) {
      req.files.add(await http.MultipartFile.fromPath('files', f.path));
    }
    _logRequest('POST', url, body: 'multipart ${files.length} file');
    final response = await _send(() async => http.Response.fromStream(await client.send(req)), timeout: uploadTimeout);
    _logResponse('POST', url, response);
    _checkNotSwitched(as, generation);
    dynamic body;
    try {
      body = jsonDecode(response.body);
    } catch (_) {
      throw ApiException('BAD_RESPONSE', viMessage('BAD_RESPONSE', ''));
    }
    if (body is List) {
      return body.whereType<Map>().map((e) => '${e['url']}').where((u) => u.isNotEmpty && u != 'null').toList();
    }
    if (body is Map && body['error'] != null) throw parseApiError(body['error'] as Map);
    throw ApiException('UPLOAD_FAILED', 'Tải ảnh thất bại (${response.statusCode})');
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
