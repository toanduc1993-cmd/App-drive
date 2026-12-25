import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/labels.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/count_store.dart';
import '../services/offline_store.dart';
import '../services/sync_queue.dart';
import '../services/token_storage.dart';
import '../services/xeca_api.dart';
import 'session_provider.dart';

/// Lớp gọi API dùng chung.
final xecaApiProvider = Provider<XecaApi>((ref) => const XecaApi());

/// Tài khoản đang dùng (đã chuẩn hoá) — khoá của dữ liệu đã lưu và hàng đợi.
String? _account(Ref ref) {
  final u = ref.watch(activeAccountProvider);
  return u == null ? null : TokenStorage.normalize(u);
}

/// "Việc của tôi" theo tab: 'active' | 'done'. Làm mới bằng ref.invalidate(jobsProvider).
/// Theo dõi tài khoản đang dùng → chuyển tài khoản là tải lại, không giữ dữ liệu của tài khoản cũ.
/// Ngoại tuyến → dữ liệu đã lưu (SPEC §4.8).
final jobsProvider = FutureProvider.autoDispose.family<List<Job>, String>((ref, filter) async {
  final account = _account(ref);
  final api = ref.read(xecaApiProvider);
  try {
    final raw = await api.myJobsRaw(filter);
    if (account != null) {
      // Việc đang có thao tác chờ đồng bộ: giữ bản dự đoán thay cho bản server (chưa nhận thao tác).
      final pending = SyncQueue.instance.pendingFor(account).map((i) => i.requestId).toSet();
      final cached = pending.isEmpty ? null : await OfflineStore.loadJobs(account, filter);
      final merged = [
        for (final j in raw)
          pending.contains(j['id']) ? (cached?.jobs.where((c) => c['id'] == j['id']).firstOrNull ?? j) : j,
      ];
      await OfflineStore.saveJobs(account, filter, merged);
      if (filter == 'active') {
        await _refreshDiffDetails(api, account, merged);
        unawaited(_prefetch(api, account, merged));
        // Bản đếm dở của đơn đã qua bước đếm (hoặc không còn là việc của mình): xoá cùng ảnh trên máy (đợt B mục 2b.4).
        unawaited(CountStore.prune(account, {for (final j in merged) '${j['id']}': '${j['status']}'}));
      }
      return merged.map(Job.fromJson).toList();
    }
    return raw.map(Job.fromJson).toList();
  } on ApiException catch (e) {
    if (e.code != 'NETWORK' || account == null) rethrow;
    final cached = await OfflineStore.loadJobs(account, filter);
    if (cached == null) rethrow;
    return cached.jobs.map(Job.fromJson).toList();
  }
});

/// Máy chủ trả "Xác nhận biên bản chênh lệch" suốt từ lúc bàn giao tới khi đóng đơn; biên bản còn chờ hay không chỉ có trong chi
/// tiết đơn. Tải lại chi tiết các đơn đó TRƯỚC khi hiện danh sách — bản đã lưu có thể cũ hơn biên bản (đơn ngoài 30 đơn tải sẵn,
/// vừa chuyển tài khoản), khi đó thẻ đơn xếp nhầm vào "Đã xong".
Future<void> _refreshDiffDetails(XecaApi api, String account, List<Map<String, dynamic>> jobs) async {
  final ids = [
    for (final j in jobs)
      if ((j['actions'] as List? ?? const []).contains('confirm_diff_report') && SyncQueue.instance.pendingFor(account, '${j['id']}').isEmpty)
        '${j['id']}',
  ];
  for (final id in ids.take(10)) {
    try {
      await OfflineStore.saveDetail(account, id, await api.detailRaw(id, as: account));
    } on ApiException catch (e) {
      if (e.code == 'NETWORK') return;
    }
  }
}

/// Tải sẵn chi tiết các việc đang làm để dùng khi ngoại tuyến (URD 8.1, tối đa 30).
Future<void> _prefetch(XecaApi api, String account, List<Map<String, dynamic>> jobs) async {
  for (final j in jobs.take(30)) {
    final id = '${j['id']}';
    if (SyncQueue.instance.pendingFor(account, id).isNotEmpty) continue;
    try {
      await OfflineStore.saveDetail(account, id, await api.detailRaw(id, as: account));
    } on ApiException catch (e) {
      debugPrint('prefetch $id bỏ qua: ${e.code}');
      if (e.code == 'NETWORK') return;
    }
  }
}

/// Chi tiết 1 yêu cầu. Còn thao tác chờ đồng bộ → bản dự đoán đã lưu; ngoại tuyến → bản đã lưu.
final detailProvider = FutureProvider.autoDispose.family<RequestDetail, String>((ref, id) async {
  final account = _account(ref);
  if (account != null && SyncQueue.instance.pendingFor(account, id).isNotEmpty) {
    final cached = await OfflineStore.loadDetail(account, id);
    if (cached != null) return RequestDetail.fromJson(cached.detail);
  }
  try {
    final raw = await ref.read(xecaApiProvider).detailRaw(id);
    if (account != null) await OfflineStore.saveDetail(account, id, raw);
    return RequestDetail.fromJson(raw);
  } on ApiException catch (e) {
    if (e.code != 'NETWORK' || account == null) rethrow;
    final cached = await OfflineStore.loadDetail(account, id);
    if (cached == null) rethrow;
    return RequestDetail.fromJson(cached.detail);
  }
});

/// Thời điểm lưu danh sách (hiện "cập nhật lúc …" khi không có mạng).
final jobsSavedAtProvider = FutureProvider.autoDispose.family<DateTime?, String>((ref, filter) async {
  final account = _account(ref);
  return account == null ? null : OfflineStore.savedAt(account, filter);
});

/// Gợi ý chuyển tài khoản (SPEC §4.6): tài khoản đã lưu khác đang có thao tác ở yêu cầu này.
class SwitchSuggestion {
  final String username;
  final String actionTitle;
  const SwitchSuggestion(this.username, this.actionTitle);
}

final switchSuggestionProvider = FutureProvider.autoDispose.family<SwitchSuggestion?, String>((ref, id) async {
  final session = ref.watch(sessionProvider);
  for (final a in session.others.where((a) => a.hasSession)) {
    try {
      final d = await ref.read(xecaApiProvider).detail(id, as: a.username);
      final spec = visibleActions(d).where((s) => !s.danger).firstOrNull;
      if (spec != null) return SwitchSuggestion(a.username, spec.title);
    } on ApiException catch (e) {
      // Tài khoản này không được giao yêu cầu (NOT_FOUND/FORBIDDEN) hoặc phiên hết hạn → thử tài khoản sau.
      debugPrint('switchSuggestion: ${a.username} bỏ qua (${e.code})');
    }
  }
  return null;
});

/// Đơn này có biên bản chênh lệch tại bến đang chờ xác nhận không — theo chi tiết đã lưu trên máy ("Việc của tôi" không có
/// thông tin chứng từ). Dùng để chỉ nhắc "Xác nhận biên bản chênh lệch" khi thật sự có biên bản chờ (1.1.2+10).
final pendingDiffReportProvider = FutureProvider.autoDispose.family<bool, String>((ref, id) async {
  // Đọc lại bản đã lưu mỗi lần danh sách việc tải xong (chi tiết vừa được tải lại ở trên).
  ref.watch(jobsProvider('active'));
  final account = _account(ref);
  if (account == null) return false;
  final cached = await OfflineStore.loadDetail(account, id);
  if (cached == null) return false;
  return RequestDetail.fromJson(cached.detail).doc('bbcl', step: 9)?.status == 'pending';
});

/// Chi tiết đã lưu trên máy (không gọi máy chủ) — thẻ đơn lấy tên hàng từ đây khi máy chủ chưa gửi trường tên hàng.
final cachedDetailProvider = FutureProvider.autoDispose.family<RequestDetail?, String>((ref, id) async {
  // Đọc lại bản đã lưu mỗi lần danh sách việc tải xong (chi tiết vừa được tải lại ở trên).
  ref.watch(jobsProvider('active'));
  final account = _account(ref);
  if (account == null) return null;
  final cached = await OfflineStore.loadDetail(account, id);
  return cached == null ? null : RequestDetail.fromJson(cached.detail);
});
