import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/local_flow.dart';
import '../utils/uuid.dart';
import 'api_client.dart';
import 'app_info.dart';
import 'offline_store.dart';
import 'token_storage.dart';
import 'upgrade_gate.dart';
import 'xeca_api.dart';

/// 1 thao tác chờ gửi (SPEC app §4.8). [id] = op_id — gửi lại bao nhiêu lần server cũng chỉ ghi 1 lần.
class QueueItem {
  final String id;
  final String account;
  final String requestId;
  final String requestCode;
  final String action;
  final String title;
  final Map<String, dynamic> input;
  /// Ảnh chụp khi chưa tải lên được: [{path, kind, taken_at?, lat?, lng?}] — tải lên trước khi gửi thao tác.
  final List<Map<String, dynamic>> pendingPhotos;
  final Map<String, dynamic> ctx;
  final DateTime createdAt;
  /// Đợt B: thao tác này chỉ gửi sau khi thao tác [dependsOn] (cùng đơn) đã được máy chủ ghi nhận — vd `ship` sau `receive_px`,
  /// `request_stock_in` sau `start_transit`. Thao tác trước bị từ chối thì thao tác này không gửi.
  final String? dependsOn;
  String state; // pending | waiting | rejected
  String? error;
  int attempts;

  QueueItem({
    required this.id, required this.account, required this.requestId, required this.requestCode, required this.action,
    required this.title, required this.input, required this.pendingPhotos, required this.ctx, required this.createdAt,
    this.state = 'pending', this.error, this.attempts = 0, this.dependsOn,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'account': account, 'request_id': requestId, 'request_code': requestCode, 'action': action,
        'title': title, 'input': input, 'pending_photos': pendingPhotos, 'ctx': ctx,
        'created_at': createdAt.toIso8601String(), 'state': state, 'error': error, 'attempts': attempts,
        if (dependsOn != null) 'depends_on': dependsOn,
      };

  factory QueueItem.fromJson(Map j) => QueueItem(
        id: '${j['id']}', account: '${j['account']}', requestId: '${j['request_id']}', requestCode: '${j['request_code'] ?? ''}',
        action: '${j['action']}', title: '${j['title'] ?? j['action']}',
        input: Map<String, dynamic>.from(j['input'] as Map? ?? const {}),
        pendingPhotos: (j['pending_photos'] as List? ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList(),
        ctx: Map<String, dynamic>.from(j['ctx'] as Map? ?? const {}),
        createdAt: DateTime.parse('${j['created_at']}'),
        state: '${j['state'] ?? 'pending'}', error: j['error'] as String?, attempts: (j['attempts'] as num?)?.toInt() ?? 0,
        dependsOn: j['depends_on'] as String?,
      );
}

enum SubmitResult { sent, queued }

/// Hàng đợi thao tác ngoại tuyến (SPEC app §4.8): ghi trước, gửi sau, theo thứ tự thời gian, thử lại mỗi 15 giây.
class SyncQueue extends ChangeNotifier {
  SyncQueue._();
  static final SyncQueue instance = SyncQueue._();

  static String get _key => AppConfig.instance.ns('sync_queue_v1');
  static const retryEvery = Duration(seconds: 15);

  final List<QueueItem> _items = [];
  bool _loaded = false;
  Future<void>? _flushing;
  Timer? _timer;

  /// Gọi sau mỗi thao tác đồng bộ xong (UI làm mới dữ liệu).
  void Function(QueueItem item)? onSynced;

  /// Nghe "máy chủ đã ghi nhận thao tác" ngoài giao diện — vd xoá bản đếm dở (đợt B mục 2b) chỉ khi đã ghi nhận.
  final List<void Function(QueueItem item)> _recorded = [];
  void addRecordedListener(void Function(QueueItem item) f) {
    if (!_recorded.contains(f)) _recorded.add(f);
  }

  void _notifyRecorded(QueueItem item) {
    onSynced?.call(item);
    for (final f in List.of(_recorded)) {
      f(item);
    }
  }

  /// Đường dẫn ảnh trên máy mà hàng đợi còn cần (chưa gửi xong) — không được xoá.
  Set<String> get photoPathsInUse => {for (final i in _items) for (final p in i.pendingPhotos) '${p['path']}'};

  List<QueueItem> get items => List.unmodifiable(_items);
  List<QueueItem> pendingFor(String account, [String? requestId]) => _items
      .where((i) => i.account == account && i.state != 'rejected' && (requestId == null || i.requestId == requestId))
      .toList();
  List<QueueItem> rejectedFor(String account) => _items.where((i) => i.account == account && i.state == 'rejected').toList();
  int get pendingCount => _items.where((i) => i.state != 'rejected').length;

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null) {
      _items.addAll((jsonDecode(raw) as List).whereType<Map>().map(QueueItem.fromJson));
    }
    _loaded = true;
    _schedule();
    notifyListeners();
  }

  /// Đổi môi trường: bỏ hàng đợi trong bộ nhớ, nạp hàng đợi của môi trường mới (khoá riêng — AppConfig.ns).
  Future<void> reloadForEnvironment() async {
    _items.clear();
    _loaded = false;
    _timer?.cancel();
    _timer = null;
    await load();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_items.map((i) => i.toJson()).toList()));
  }

  void _schedule() {
    if (pendingCount > 0) {
      _timer ??= Timer.periodic(retryEvery, (_) => kick());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Kiểm thử giao diện: thay việc chép ảnh vào thư mục của ứng dụng.
  @visibleForTesting
  static Future<String> Function(File f)? keepPhotoOverride;

  /// Chép ảnh vào thư mục riêng của app — không bị hệ điều hành dọn như cache (SPEC §4.8).
  static Future<String> keepPhoto(File f) async {
    if (keepPhotoOverride != null) return keepPhotoOverride!(f);
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/${AppConfig.instance.storageDir}/pending_photos');
    await dir.create(recursive: true);
    final dest = '${dir.path}/${uuidV4()}.jpg';
    await f.copy(dest);
    return dest;
  }

  /// Ghi thao tác vào hàng đợi rồi thử gửi ngay. Lỗi nghiệp vụ ở lần gửi ngay → ném ApiException
  /// (form hiện lỗi như khi có mạng) và KHÔNG giữ trong hàng đợi.
  Future<SubmitResult> submit(QueueItem item, {int? expectedVersion}) async {
    await load();
    _items.add(item);
    await _save();
    notifyListeners();
    // Thao tác trước (cùng chuỗi) còn chờ gửi: thao tác này xếp sau, gửi ở nền theo đúng thứ tự.
    if (item.dependsOn != null && _items.any((i) => i.id == item.dependsOn)) {
      await _applyLocally(item);
      _schedule();
      notifyListeners();
      return SubmitResult.queued;
    }
    try {
      await _send(item, expectedVersion: expectedVersion);
      await _remove(item);
      _notifyRecorded(item);
      return SubmitResult.sent;
    } on ApiException catch (e) {
      if (e.code == 'UPGRADE_REQUIRED') UpgradeGate.rejected(e.details.join(' '));
      final outcome = classifyError(e.code);
      if (outcome == QueueOutcome.rejected) {
        await _remove(item);
        rethrow;
      }
      item.state = outcome == QueueOutcome.waiting ? 'waiting' : 'pending';
      item.error = e.message;
      item.attempts++;
      await _save();
      await _applyLocally(item);
      _schedule();
      notifyListeners();
      return SubmitResult.queued;
    }
  }

  /// Ghi thao tác vào hàng đợi và trả về NGAY, gửi ở nền (1.1.2+10): dùng khi ảnh còn đang tải lên lúc tài xế bấm xác nhận —
  /// không bắt tài xế đứng chờ ảnh. Ảnh chờ đi cùng thao tác; máy chủ từ chối thì báo ở "Việc của tôi" như thao tác ngoại tuyến.
  Future<void> enqueue(QueueItem item) async {
    await load();
    _items.add(item);
    await _save();
    await _applyLocally(item);
    _schedule();
    notifyListeners();
    unawaited(kick());
  }

  /// Thao tác của yêu cầu này đang gửi ảnh ở nền (còn ảnh chưa tải lên).
  bool sendingPhotos(String account, String requestId) =>
      pendingFor(account, requestId).any((i) => i.pendingPhotos.isNotEmpty);

  /// Gửi các thao tác đang chờ (single-flight).
  Future<void> kick() {
    return _flushing ??= _flush().whenComplete(() => _flushing = null);
  }

  Future<void> _flush() async {
    await load();
    final blocked = <String>{}; // yêu cầu có thao tác trước chưa gửi được → giữ thứ tự
    final ordered = _items.where((i) => i.state != 'rejected').toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final item in ordered) {
      final key = '${item.account}:${item.requestId}';
      if (blocked.contains(key)) continue;
      final dep = item.dependsOn == null ? null : _items.where((i) => i.id == item.dependsOn).firstOrNull;
      if (dep != null && dep.state == 'rejected') {
        // Thao tác trước bị từ chối: không gửi thao tác sau (vd không gửi "hoàn tất" khi "đã giao" chưa được ghi nhận).
        item.state = 'rejected';
        item.error = 'Chưa gửi vì bước "${dep.title}" chưa được ghi nhận — mở đơn để làm lại';
        await _save();
        notifyListeners();
        continue;
      }
      if (dep != null) {
        blocked.add(key);
        continue;
      }
      if (await TokenStorage.tokensOf(item.account) == null) {
        item.error = 'Cần đăng nhập lại tài khoản ${item.account} để đồng bộ';
        blocked.add(key);
        continue;
      }
      try {
        await _send(item);
        await _remove(item);
        _notifyRecorded(item);
      } on ApiException catch (e) {
        item.attempts++;
        item.error = e.message;
        if (e.code == 'UPGRADE_REQUIRED') UpgradeGate.rejected(e.details.join(' '));
        switch (classifyError(e.code)) {
          case QueueOutcome.rejected:
            item.state = 'rejected';
          case QueueOutcome.waiting:
            item.state = 'waiting';
            blocked.add(key);
          case QueueOutcome.retry:
            blocked.add(key);
            if (e.code == 'NETWORK') {
              await _save();
              notifyListeners();
              _schedule();
              return; // mất mạng: dừng, lần sau thử lại cả hàng
            }
        }
        await _save();
        notifyListeners();
      }
    }
    _schedule();
    notifyListeners();
  }

  Future<void> _send(QueueItem item, {int? expectedVersion}) async {
    const api = XecaApi();
    // Ảnh chờ: tải lên trước, ghi url vào input (lưu lại ngay — gửi lại không tải trùng).
    while (item.pendingPhotos.isNotEmpty) {
      final p = item.pendingPhotos.first;
      final f = File('${p['path']}');
      if (!await f.exists()) {
        item.pendingPhotos.removeAt(0);
        continue;
      }
      final urls = await api.upload([f], as: item.account);
      final meta = {for (final k in const ['taken_at', 'lat', 'lng']) if (p[k] != null) k: p[k]};
      item.input['photos'] = [
        ...(item.input['photos'] as List? ?? const []),
        for (final u in urls) {'url': u, 'kind': p['kind'], ...meta},
      ];
      item.pendingPhotos.removeAt(0);
      await _save();
      await f.delete().catchError((Object e) {
        debugPrint('SyncQueue: không xoá được ảnh tạm ${f.path}: $e');
        return f;
      });
    }
    // Gửi từ hàng đợi KHÔNG kèm expected_version: server kiểm điều kiện lúc nhận (URD 8.1).
    // device_now = giờ máy LÚC GỬI: server so với giờ server để biết đồng hồ máy lệch bao nhiêu (YCBS-01 §12.1);
    // client_time vẫn là lúc bấm xác nhận. app_version: máy chủ từ chối bản thấp hơn bản tối thiểu (§12.3).
    final ctx = {
      ...item.ctx,
      'device_now': DateTime.now().toUtc().toIso8601String(),
      if (AppInfo.version.isNotEmpty) 'app_version': AppInfo.version,
      if (expectedVersion != null) 'expected_version': expectedVersion,
    };
    await api.actAs(item.requestId, item.action, item.input, ctx, as: item.account);
  }

  Future<void> _remove(QueueItem item) async {
    _items.remove(item);
    await _save();
    _schedule();
    notifyListeners();
  }

  /// Cập nhật dữ liệu đã lưu theo dự đoán để tài xế làm tiếp khi ngoại tuyến.
  Future<void> _applyLocally(QueueItem item) async {
    final cached = await OfflineStore.loadDetail(item.account, item.requestId);
    if (cached != null) {
      await OfflineStore.saveDetail(item.account, item.requestId, applyLocally(cached.detail, item.action, item.input, at: item.createdAt));
    }
    final jobs = await OfflineStore.loadJobs(item.account, 'active');
    if (jobs != null) {
      await OfflineStore.saveJobs(item.account, 'active',
          [for (final j in jobs.jobs) j['id'] == item.requestId ? applyToJob(j, item.action) : j]);
    }
  }

  @visibleForTesting
  void resetForTest() {
    _items.clear();
    _loaded = false;
    _flushing = null;
    _timer?.cancel();
    _timer = null;
    onSynced = null;
  }

  /// Tài xế đã đọc lý do bị từ chối.
  Future<void> dismiss(QueueItem item) => _remove(item);

  /// Gỡ tài khoản khỏi máy: bỏ các thao tác của tài khoản đó.
  Future<int> dropAccount(String account) async {
    final n = _items.where((i) => i.account == account).length;
    _items.removeWhere((i) => i.account == account);
    await _save();
    _schedule();
    notifyListeners();
    return n;
  }
}
