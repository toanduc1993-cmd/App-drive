import '../models/models.dart';
import '../utils/uuid.dart';
import 'device_info_service.dart';
import 'location_service.dart';
import 'sync_queue.dart';

/// Đợt B — gửi một thao tác qua hàng đợi (có mạng gửi ngay, mất mạng gửi sau). Dùng cho các màn gửi thẳng không có ô nhập
/// ("Tôi đã tới bến", "Nhận việc") và các màn gộp hai thao tác (nhận phiếu + nhận hàng xuất kho; bước 10 + bước 11).
class ActionRunner {
  /// Gửi [action]; lỗi nghiệp vụ ở lần gửi ngay → ném ApiException (màn hiện "Vì sao / Bạn làm gì").
  /// [dependsOn]: chỉ gửi sau khi thao tác đó được ghi nhận.
  static Future<({SubmitResult result, String opId})> run({
    required String account,
    required RequestDetail d,
    required String action,
    required String title,
    Map<String, dynamic> input = const {},
    List<Map<String, dynamic>> pendingPhotos = const [],
    double? lat,
    double? lng,
    String? opId,
    String? dependsOn,
    bool background = false,
    bool withVersion = true,
  }) async {
    final id = opId ?? uuidV4();
    final now = DateTime.now();
    var la = lat, lo = lng;
    if (la == null || lo == null) {
      // Vị trí gửi kèm lặng lẽ như trước (đợt B không hiện dòng vị trí).
      final p = await LocationService.current();
      la = p?.lat;
      lo = p?.lng;
    }
    final item = QueueItem(
      id: id, account: account, requestId: d.job.id, requestCode: d.job.code, action: action, title: title,
      input: Map<String, dynamic>.from(input), pendingPhotos: pendingPhotos,
      ctx: {
        'op_id': id,
        'client_time': now.toUtc().toIso8601String(),
        'device': await DeviceInfoService.getDeviceId(),
        if (la != null) 'lat': la,
        if (lo != null) 'lng': lo,
      },
      createdAt: now,
      dependsOn: dependsOn,
    );
    if (background) {
      await SyncQueue.instance.enqueue(item);
      return (result: SubmitResult.queued, opId: id);
    }
    final r = await SyncQueue.instance.submit(item, expectedVersion: withVersion && dependsOn == null ? d.version : null);
    return (result: r, opId: id);
  }
}
