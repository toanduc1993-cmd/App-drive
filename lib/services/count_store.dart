import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/count_state.dart';

/// Đợt B mục 2b.4 — lưu phần đếm dở trên máy sau mỗi lần bấm, theo tài khoản, đơn và bước (hai tài khoản trên một máy không
/// lẫn nhau; tắt ứng dụng, mất mạng, khởi động lại máy vẫn đếm tiếp). Ảnh chụp nằm trong thư mục riêng của ứng dụng.
class CountStore {
  static const _prefix = 'count_v1|';
  static String _key(String account, String requestId, int step) => AppConfig.instance.ns('$_prefix$account|$requestId|$step');

  static Future<CountDraft?> load(String account, String requestId, int step) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key(account, requestId, step));
    if (raw == null) return null;
    try {
      return CountDraft.fromJson(jsonDecode(raw) as Map);
    } on Object {
      return null;
    }
  }

  static Future<void> save(String account, String requestId, int step, CountDraft d) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key(account, requestId, step), jsonEncode(d.toJson()));
  }

  /// Xoá khi thao tác thành công ([deletePhotos] = false: ảnh đã chuyển sang hàng đợi gửi).
  static Future<void> clear(String account, String requestId, int step, {bool deletePhotos = false}) async {
    final p = await SharedPreferences.getInstance();
    final k = _key(account, requestId, step);
    if (deletePhotos) await _deleteLocal(p.getString(k));
    await p.remove(k);
  }

  /// Đơn không còn ở bước đếm (hoặc không còn trong "Việc của tôi"): xoá bản đếm và ảnh trên máy.
  /// [status]: trạng thái hiện tại theo mã đơn của tài khoản này.
  static Future<void> prune(String account, Map<String, String> status) async {
    final p = await SharedPreferences.getInstance();
    final head = AppConfig.instance.ns('$_prefix$account|');
    for (final k in p.getKeys().where((k) => k.startsWith(head)).toList()) {
      final parts = k.substring(head.length).split('|');
      if (parts.length != 2) continue;
      final s = status[parts[0]];
      if (s != null && countStepOpen(int.tryParse(parts[1]) ?? 0, s)) continue;
      await _deleteLocal(p.getString(k));
      await p.remove(k);
    }
  }

  static Future<void> _deleteLocal(String? raw) async {
    if (raw == null) return;
    try {
      for (final ph in CountDraft.fromJson(jsonDecode(raw) as Map).allPhotos) {
        if (ph.localPath != null) await File(ph.localPath!).delete().then<void>((_) {}, onError: (_) {});
      }
    } on Object {
      // bản lưu hỏng: bỏ qua, chỉ xoá khoá
    }
  }
}
