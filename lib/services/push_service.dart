import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'app_info.dart';
import 'token_storage.dart';
import 'xeca_api.dart';

/// Thông báo mở/nhận từ push (server gửi `data = {type: 'kv_request', request_id, code, username}`).
/// [requestId] rỗng = thông báo không gắn yêu cầu (vd thông báo thử) — chỉ hiển thị, không mở màn nào.
class PushTarget {
  final String requestId;
  final String? code;
  final String? username;
  final String? title;
  final String? body;
  const PushTarget({required this.requestId, this.code, this.username, this.title, this.body});

  bool get hasRequest => requestId.isNotEmpty;
}

/// Thông báo đến khi app đang mở: Android/iOS KHÔNG tự hiện → app hiện thanh báo cho mọi tin có tiêu đề/nội dung.
PushTarget? foregroundTarget(Map<String, dynamic> data, String? title, String? body) {
  final t = parsePushData(data, title: title, body: body);
  if (t != null) return t;
  if ((title ?? '').isEmpty && (body ?? '').isEmpty) return null;
  return PushTarget(requestId: '', title: title, body: body);
}

/// Bóc data của thông báo; null nếu không phải thông báo yêu cầu vận chuyển.
PushTarget? parsePushData(Map<String, dynamic> data, {String? title, String? body}) {
  if (data['type'] != 'kv_request') return null;
  final id = '${data['request_id'] ?? ''}';
  if (id.isEmpty) return null;
  final u = '${data['username'] ?? ''}';
  return PushTarget(requestId: id, code: data['code'] as String?, username: u.isEmpty ? null : TokenStorage.normalize(u),
      title: title, body: body);
}

enum PushRoute {
  /// Đúng tài khoản đang dùng → mở chi tiết.
  open,
  /// Tài khoản khác đã lưu, còn phiên → chuyển tài khoản rồi mở (SPEC §4.6).
  switchAccount,
  /// Tài khoản khác đã lưu nhưng cần đăng nhập lại.
  login,
  /// Tài khoản không còn trên máy → bỏ qua.
  ignore,
}

PushRoute routeFor(PushTarget t, String? active, List<SavedAccount> accounts) {
  if (t.username == null || t.username == active) return PushRoute.open;
  final saved = accounts.where((a) => a.username == t.username).firstOrNull;
  if (saved == null) return PushRoute.ignore;
  return saved.hasSession ? PushRoute.switchAccount : PushRoute.login;
}

/// Thông báo đẩy FCM (SPEC app §4.7). Firebase cấu hình qua `--dart-define` — thiếu thì tắt, app vẫn chạy.
class PushService {
  PushService._();
  static final PushService instance = PushService._();

  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const _iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

  static String get _appId => defaultTargetPlatform == TargetPlatform.iOS ? _iosAppId : _androidAppId;
  static bool get configured =>
      _projectId.isNotEmpty && _senderId.isNotEmpty && _apiKey.isNotEmpty && _appId.isNotEmpty;

  final _foreground = StreamController<PushTarget>.broadcast();
  final _opened = StreamController<PushTarget>.broadcast();

  /// Thông báo đến khi app đang mở.
  Stream<PushTarget> get foreground => _foreground.stream;

  /// Kiểm thử / bản xem thử: giả một thông báo đến khi app đang mở.
  @visibleForTesting
  void emitForegroundForTest(PushTarget t) => _foreground.add(t);

  /// Người dùng bấm vào thông báo (app nền).
  Stream<PushTarget> get opened => _opened.stream;

  /// Thông báo đã mở app từ trạng thái tắt — xử lý sau khi vào được phiên.
  PushTarget? initialTarget;

  bool _ready = false;
  bool _permissionAsked = false;
  String? _token;
  final Set<String> _registered = {};
  List<SavedAccount> _lastAccounts = const [];

  bool get ready => _ready;

  Future<void> init() async {
    if (!configured) {
      debugPrint('Push: thiếu FIREBASE_* (--dart-define) — tắt thông báo đẩy');
      return;
    }
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(apiKey: _apiKey, appId: _appId, messagingSenderId: _senderId, projectId: _projectId),
      );
      FirebaseMessaging.onMessage.listen((m) {
        final t = foregroundTarget(m.data, m.notification?.title, m.notification?.body);
        if (t != null) _foreground.add(t);
      });
      FirebaseMessaging.onMessageOpenedApp.listen((m) {
        final t = parsePushData(m.data);
        if (t != null) _opened.add(t);
      });
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) initialTarget = parsePushData(initial.data);
      FirebaseMessaging.instance.onTokenRefresh.listen((t) {
        _token = t;
        _registered.clear();
        unawaited(syncAccounts(_lastAccounts));
      });
      _ready = true;
    } catch (e) {
      debugPrint('Push: không khởi tạo được Firebase — tắt thông báo đẩy: $e');
    }
  }

  Future<String?> _ensureToken() async {
    if (!_ready) return null;
    if (!_permissionAsked) {
      _permissionAsked = true;
      final s = await FirebaseMessaging.instance.requestPermission();
      if (s.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('Push: người dùng từ chối quyền thông báo');
      }
    }
    try {
      _token ??= await FirebaseMessaging.instance.getToken();
    } catch (e) {
      // iOS chưa có APNs token (chưa bật capability / chưa cấu hình APNs key) → thử lại lần sau.
      debugPrint('Push: chưa lấy được FCM token: $e');
    }
    return _token;
  }

  /// Đăng ký token cho mọi tài khoản đã lưu còn phiên (SPEC §4.7). Gọi khi đăng nhập / thêm / chuyển tài khoản.
  Future<void> syncAccounts(List<SavedAccount> accounts) async {
    _lastAccounts = accounts;
    final token = await _ensureToken();
    if (token == null) return;
    for (final a in accounts.where((a) => a.hasSession && !_registered.contains(a.username))) {
      try {
        await const XecaApi().registerDevice(token, _platform, AppInfo.label, as: a.username);
        _registered.add(a.username);
      } on ApiException catch (e) {
        debugPrint('Push: đăng ký thiết bị cho ${a.username} lỗi: ${e.code}');
      }
    }
  }

  /// Gỡ token khỏi [username] trên server — gọi TRƯỚC khi xoá phiên của tài khoản đó.
  Future<void> unregister(String username) async {
    _registered.remove(username);
    final token = _token;
    if (!_ready || token == null) return;
    try {
      await const XecaApi().unregisterDevice(token, as: username);
    } on ApiException catch (e) {
      debugPrint('Push: gỡ thiết bị cho $username lỗi: ${e.code}');
    }
  }

  static String get _platform => Platform.isIOS ? 'ios' : 'android';
}
