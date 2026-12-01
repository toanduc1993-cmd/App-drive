// YCBS-03 Gói C — số kiện trên ứng dụng (xecakhovan/docs/xeca/spec/SPEC-ycbs03-goi-C-so-kien.md).
// Tệp mẫu test/fixtures/goi-c/detail_b9_packs.json: chi tiết yêu cầu có phần "packs" do máy chủ tính (lib/packs.js view) —
// kiểm thử XECA (test_packs.js) so phần này với hàm máy chủ khi chạy cạnh ứng dụng.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/services/offline_store.dart';
import 'package:xeca_driver/services/sync_queue.dart';
import 'package:xeca_driver/services/token_storage.dart';

Map<String, dynamic> fixture() =>
    jsonDecode(File('test/fixtures/goi-c/detail_b9_packs.json').readAsStringSync()) as Map<String, dynamic>;
RequestDetail detailOf(Map<String, dynamic> j) => RequestDetail.fromJson(j);
http.Response res(Object body, int code) =>
    http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  group('Số kiện — hiển thị và xác nhận nhanh theo kiện', () {
    final spec = actionSpecs['receive_handover']!;

    test('tiêu chí 1: dòng 25 chai hiện "2 thùng + 1 chai", phải nhận 3 kiện (2 thùng + 1 kiện gom lẻ)', () {
      final d = detailOf(fixture());
      expect(d.packs!.lines['l1'], '2 thùng + 1 chai');
      expect(d.packs!.expected, 3);
      expect(d.packs!.text, '3 kiện (2 thùng + 1 kiện gom lẻ)');
      expect(packsMode(spec, d), 'quick');
    });

    test('tiêu chí 2: bước 9 nhập đúng 3 kiện -> ẩn bảng từng dòng, gửi số kiện và số từng dòng = số phải nhận', () {
      final d = detailOf(fixture());
      final s = initialState(spec, d)
        ..packsReceived = 3
        ..handoverCode = '123456'
        ..photos.add(const Photo('/a/hang.jpg', 'goods'));
      expect(showLines(spec, d, s), isFalse);
      expect(validateForm(spec, d, s), isEmpty);
      final input = buildInput(spec, d, s);
      expect(input['packs_received'], 3);
      expect(input['lines'], [{'request_line': 'l1', 'qty': 25}]);
    });

    test('tiêu chí 2: nhập 2 kiện -> hiện bảng từng dòng, bắt buộc lý do và ảnh', () {
      final d = detailOf(fixture());
      final s = initialState(spec, d)
        ..packsReceived = 2
        ..handoverCode = '123456';
      expect(showLines(spec, d, s), isTrue);
      expect(packsMismatch(spec, d, s), isTrue);
      final errors = validateForm(spec, d, s);
      expect(errors, containsAll(['Số kiện lệch (2/3): nhập lý do', 'Số kiện lệch (2/3): chụp ít nhất 1 ảnh']));
      s
        ..reason = 'Thiếu 1 kiện gom lẻ'
        ..photos.add(const Photo('/a/hang.jpg', 'goods'));
      s.lines['l1'] = LineEntry(24, 'Thiếu 1 chai');
      expect(validateForm(spec, d, s), isEmpty);
      final input = buildInput(spec, d, s);
      expect([input['packs_received'], input['reason'], input['lines']], [2, 'Thiếu 1 kiện gom lẻ', [{'request_line': 'l1', 'qty': 24, 'reason': 'Thiếu 1 chai'}]]);
    });

    test('bước 7: lệch kiện -> không xác nhận, chỉ dẫn "Báo chênh lệch"', () {
      final j = fixture();
      (j['request'] as Map)['status'] = 'hn_accepted';
      j['driver_actions'] = ['pick_up', 'report_pickup_diff'];
      final d = detailOf(j);
      final pick = actionSpecs['pick_up']!;
      final s = initialState(pick, d)..packsReceived = 2;
      expect(validateForm(pick, d, s), contains('Số kiện thực nhận 2 khác số kiện đã xuất 3 — bấm "Báo chênh lệch" để thủ kho điều chỉnh'));
    });

    test('tiêu chí 3: bước 18 vẫn nhập từng dòng, thêm ô số kiện thực giao (không bắt buộc)', () {
      final j = fixture();
      (j['request'] as Map<String, dynamic>).addAll({'leg': 2, 'status': 'shipped'});
      final d = detailOf(j);
      final deliver = actionSpecs['deliver']!;
      final s = initialState(deliver, d);
      expect(packsMode(deliver, d), 'count');
      expect(showLines(deliver, d, s), isTrue);
      expect(buildInput(deliver, d, s).containsKey('packs_received'), isFalse);
      s.packsReceived = 3;
      expect(buildInput(deliver, d, s)['packs_received'], 3);
    });

    test('máy chủ chưa bật / bản máy chủ cũ (không có packs): như trước, không gửi số kiện', () {
      final j = fixture()..remove('packs');
      final d = detailOf(j);
      final s = initialState(spec, d)..packsReceived = 3;
      expect(d.packs, isNull);
      expect(showLines(spec, d, s), isTrue);
      expect(buildInput(spec, d, s).containsKey('packs_received'), isFalse);
      final off = detailOf(fixture()..['packs'] = {'enabled': false});
      expect(off.packs, isNull);
    });
  });

  group('Số kiện — ngoại tuyến (tiêu chí 4)', () {
    const account = 'taixe.sn01';
    late List<http.Request> calls;
    late http.Response Function(http.Request) server;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      AppConfig.init(env: Environment.dev);
      SyncQueue.instance.resetForTest();
      calls = [];
      server = (_) => res({'data': {'status': 'handed_over'}, 'error': null, 'meta': {}}, 200);
      ApiClient.client = MockClient((req) async {
        calls.add(req);
        return server(req);
      });
      final exp = DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch ~/ 1000;
      await TokenStorage.saveTokens(account: account, token: 't', refreshToken: 'r', exp: exp);
      await TokenStorage.setActive(account);
      await OfflineStore.saveDetail(account, 'r1', fixture());
    });

    test('bước 9 xác nhận theo kiện khi mất mạng: số kiện có trong bản lưu; có mạng lại thì lên máy chủ đúng một lần', () async {
      final cached = await OfflineStore.loadDetail(account, 'r1');
      final d = RequestDetail.fromJson(cached!.detail);
      expect(d.packs!.expected, 3, reason: 'bản lưu ngoại tuyến có số kiện phải nhận');
      final spec = actionSpecs['receive_handover']!;
      final s = initialState(spec, d)
        ..packsReceived = 3
        ..handoverCode = '123456'
        ..photos.add(const Photo('/a/hang.jpg', 'goods'));
      final item = QueueItem(id: 'op-c-b9', account: account, requestId: 'r1', requestCode: 'KV1-THU-C1', action: spec.name, title: spec.title,
          input: buildInput(spec, d, s), pendingPhotos: [], ctx: {'op_id': 'op-c-b9', 'client_time': '2026-12-02T03:00:00Z'},
          createdAt: DateTime(2026, 12, 2, 10));
      server = (_) => throw const SocketException('offline');
      expect(await SyncQueue.instance.submit(item, expectedVersion: 9), SubmitResult.queued);
      server = (_) => res({'data': {'status': 'handed_over'}, 'error': null, 'meta': {}}, 200);
      calls.clear();
      await SyncQueue.instance.kick();
      await SyncQueue.instance.kick();
      expect(calls, hasLength(1), reason: 'đồng bộ hai lần, chỉ gửi một lần');
      final args = jsonDecode(calls.single.body) as List;
      expect((args[2] as Map)['packs_received'], 3);
      expect((args[3] as Map)['op_id'], 'op-c-b9', reason: 'cùng op_id — máy chủ không ghi hai lần');
      expect(SyncQueue.instance.pendingCount, 0);
    });
  });
}
