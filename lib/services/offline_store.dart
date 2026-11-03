import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Dữ liệu đã tải để dùng khi ngoại tuyến (SPEC app §4.8), theo từng tài khoản:
/// danh sách "Việc của tôi" và chi tiết các việc đang làm. Chỉ là bản sao — server là nguồn đúng.
class OfflineStore {
  static String get _prefix => AppConfig.instance.ns('cache_v1');

  static String _jobsKey(String account, String filter) => '$_prefix:$account:jobs:$filter';
  static String _detailKey(String account, String id) => '$_prefix:$account:detail:$id';

  static Future<void> _put(String key, Object data) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(key, jsonEncode({'at': DateTime.now().toIso8601String(), 'data': data}));
  }

  static Future<({DateTime at, dynamic data})?> _get(String key) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(key);
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map;
    return (at: DateTime.parse('${j['at']}'), data: j['data']);
  }

  static Future<void> saveJobs(String account, String filter, List<Map<String, dynamic>> jobs) =>
      _put(_jobsKey(account, filter), jobs);

  static Future<({DateTime at, List<Map<String, dynamic>> jobs})?> loadJobs(String account, String filter) async {
    final v = await _get(_jobsKey(account, filter));
    if (v == null) return null;
    return (at: v.at, jobs: (v.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList());
  }

  static Future<void> saveDetail(String account, String id, Map<String, dynamic> detail) =>
      _put(_detailKey(account, id), detail);

  static Future<({DateTime at, Map<String, dynamic> detail})?> loadDetail(String account, String id) async {
    final v = await _get(_detailKey(account, id));
    if (v == null) return null;
    return (at: v.at, detail: Map<String, dynamic>.from(v.data as Map));
  }

  /// Thời điểm lưu gần nhất của danh sách (hiện "cập nhật lúc …" khi ngoại tuyến).
  static Future<DateTime?> savedAt(String account, String filter) async => (await _get(_jobsKey(account, filter)))?.at;

  /// Xoá bộ nhớ của 1 tài khoản (gỡ tài khoản khỏi máy).
  static Future<void> clearAccount(String account) async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where((k) => k.startsWith('$_prefix:$account:')).toList()) {
      await p.remove(k);
    }
  }
}
