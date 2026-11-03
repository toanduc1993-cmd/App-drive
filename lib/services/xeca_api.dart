import 'dart:io';

import '../models/models.dart';
import 'api_client.dart';
import 'upgrade_gate.dart';

/// Lớp gọi API XECA Kho vận dùng cho app tài xế (SPEC app tài xế §3).
class XecaApi {
  const XecaApi();

  /// [as]: gọi bằng tài khoản đã lưu khác (SPEC §4.6) — mặc định tài khoản đang dùng.
  /// Hồ sơ + bản app tối thiểu của máy chủ (YCBS-01 §12.3): thấp hơn thì hiện màn hình buộc cập nhật.
  Future<Me> me({String? as}) async {
    final me = Me.fromJson(await ApiClient.execute('kv.request', 'me', as: as) as Map);
    UpgradeGate.check(me.minAppVersion);
    return me;
  }

  /// filter: 'active' | 'done'
  Future<List<Job>> myJobs(String filter) async {
    final data = await ApiClient.execute('kv.request', 'my_jobs', args: [filter]);
    return (data as List).whereType<Map>().map(Job.fromJson).toList();
  }

  Future<RequestDetail> detail(String id, {String? as}) async =>
      RequestDetail.fromJson(await ApiClient.execute('kv.request', 'detail', args: [id], as: as) as Map);

  /// Thao tác 1 bước. [ctx]: op_id, client_time, lat, lng, device, expected_version.
  Future<Map> act(String id, String action, Map<String, dynamic> input, Map<String, dynamic> ctx) async =>
      await ApiClient.execute('kv.request', 'act', args: [id, action, input, ctx]) as Map;

  Future<List<String>> upload(List<File> files, {String? as}) => ApiClient.upload(files, as: as);

  /// JSON thô (để lưu dùng khi ngoại tuyến, SPEC §4.8).
  Future<List<Map<String, dynamic>>> myJobsRaw(String filter, {String? as}) async =>
      ((await ApiClient.execute('kv.request', 'my_jobs', args: [filter], as: as)) as List)
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();

  Future<Map<String, dynamic>> detailRaw(String id, {String? as}) async =>
      Map<String, dynamic>.from(await ApiClient.execute('kv.request', 'detail', args: [id], as: as) as Map);

  /// Gửi 1 thao tác bằng tài khoản [as] (hàng đợi đồng bộ).
  Future<Map> actAs(String id, String action, Map<String, dynamic> input, Map<String, dynamic> ctx, {String? as}) async =>
      await ApiClient.execute('kv.request', 'act', args: [id, action, input, ctx], as: as) as Map;

  /// Token FCM cho tài khoản [as] (SPEC app §4.7) — server gắn theo tài khoản đang gọi.
  Future<void> registerDevice(String token, String platform, String appVersion, {String? as}) async =>
      ApiClient.execute('kv.device', 'register', args: [token, platform, appVersion], as: as);

  Future<void> unregisterDevice(String token, {String? as}) async =>
      ApiClient.execute('kv.device', 'unregister', args: [token], as: as);
}
