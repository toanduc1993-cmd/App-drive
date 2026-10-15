import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/local_flow.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/services/net_monitor.dart';
import 'package:xeca_driver/services/offline_store.dart';
import 'package:xeca_driver/services/sync_queue.dart';
import 'package:xeca_driver/services/token_storage.dart';

Map<String, dynamic> detailJson({String status = 'awaiting_handover', List<String> actions = const ['receive_handover']}) => {
      'request': {'id': 'r1', 'code': 'KV1-1', 'leg': 1, 'status': status, 'version': 7, 'meta': {}},
      'roles': ['drv_sn'],
      'lines': [
        {'id': 'l1', 'product_code': 'SP1', 'product_name': 'Dầu', 'qty': 10},
      ],
      'checkpoints': [
        {'step': 7, 'action': 'pick_up', 'actor': 'taixe.xeca', 'lines': [{'request_line': 'l1', 'qty': 10}]},
      ],
      'driver_actions': actions,
    };

/// Response JSON UTF-8 (lỗi nghiệp vụ có tiếng Việt).
http.Response res(Object body, [int code = 200]) =>
    http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Mạng — trạng thái theo URD 8.1', () {
    test('should go weak after a slow reply or 2 failures, offline on no connection or weak > 60s', () {
      var now = DateTime(2026, 9, 30, 8);
      final m = NetMonitor(clock: () => now);
      m.success(const Duration(seconds: 2));
      expect(m.status, NetStatus.online);
      m.success(const Duration(seconds: 11));
      expect(m.status, NetStatus.weak, reason: 'quá 10 giây');
      m.success(const Duration(seconds: 1));
      m.failure();
      expect(m.status, NetStatus.online, reason: '1 lần lỗi chưa đủ');
      m.failure();
      expect(m.status, NetStatus.weak);
      now = now.add(const Duration(seconds: 61));
      expect(m.status, NetStatus.offline, reason: 'mạng yếu kéo dài quá 60 giây');
      m.success(const Duration(seconds: 1));
      m.failure(noConnection: true);
      expect(m.status, NetStatus.offline);
    });
  });

  group('Ngoại tuyến — dự đoán để làm tiếp', () {
    test('should move to the next driver step and keep b9 quantities for the next form', () {
      final after = applyLocally(detailJson(), 'receive_handover',
          {'lines': [{'request_line': 'l1', 'qty': 9, 'reason': 'Móp 1'}]}, at: DateTime(2026, 9, 30, 8));
      final d = RequestDetail.fromJson(after);
      expect(d.job.status, 'handed_over');
      expect(d.job.statusText, 'Đối tác đã nhận tại bến');
      expect(d.driverActions, ['start_transit']);
      expect(d.qtyAtStep(9), {'l1': 9});
      expect(detailJson()['request']['status'], 'awaiting_handover', reason: 'không sửa bản gốc');
    });

    test('should keep the device handover code on b8 so it shows offline', () {
      final after = applyLocally(detailJson(status: 'picked_up', actions: ['request_handover']), 'request_handover',
          {'handover_code': '042917'}, at: DateTime(2026, 9, 30));
      expect(RequestDetail.fromJson(after).handoverCode, '042917');
    });

    test('should classify server answers for the queue', () {
      expect(classifyError('NETWORK'), QueueOutcome.retry);
      expect(classifyError('REFRESH_TEMP'), QueueOutcome.retry);
      expect(classifyError('WAITING_COUNTERPART'), QueueOutcome.waiting);
      expect(classifyError('WAITING_SOURCE'), QueueOutcome.waiting);
      expect(classifyError('INVALID_TRANSITION'), QueueOutcome.rejected);
      expect(classifyError('VALIDATION'), QueueOutcome.rejected);
    });

    test('should send the coach plate on b9 for the consignment declaration', () {
      final spec = actionSpecs['receive_handover']!;
      final d = RequestDetail.fromJson(detailJson());
      final s = initialState(spec, d)..vehiclePlate = ' 37b-012.34 ';
      expect(buildInput(spec, d, s)['vehicle_plate'], '37B-012.34');
      expect(buildInput(spec, d, initialState(spec, d)).containsKey('vehicle_plate'), isFalse);
    });

    test('should generate a 6-digit handover code for b8 and not send local-only photos', () {
      final spec = actionSpecs['request_handover']!;
      final d = RequestDetail.fromJson(detailJson(status: 'picked_up', actions: ['request_handover']));
      final s = initialState(spec, d);
      expect(s.generatedHandoverCode, matches(RegExp(r'^\d{6}$')));
      expect(buildInput(spec, d, s)['handover_code'], s.generatedHandoverCode);

      final complete = actionSpecs['complete']!;
      final s2 = initialState(complete, d)
        ..photos.addAll([const Photo('/a.jpg', 'receipt'), const Photo('', 'goods', localPath: '/tmp/x.jpg')]);
      expect(buildInput(complete, d, s2)['photos'], [{'url': '/a.jpg', 'kind': 'receipt'}]);
    });
  });

  group('Hàng đợi đồng bộ', () {
    late List<http.Request> calls;
    late http.Response Function(http.Request) server;
    const account = 'taixe.sn01';

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      AppConfig.init(env: Environment.dev);
      SyncQueue.instance.resetForTest();
      calls = [];
      server = (_) => res({'data': {'status': 'ok'}, 'error': null, 'meta': {}}, 200);
      ApiClient.client = MockClient((req) async {
        calls.add(req);
        return server(req);
      });
      final exp = DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch ~/ 1000;
      await TokenStorage.saveTokens(account: account, token: 't', refreshToken: 'r', exp: exp);
      await TokenStorage.setActive(account);
      await OfflineStore.saveDetail(account, 'r1', detailJson());
    });

    QueueItem item(String action, {String id = 'op-1', DateTime? at, Map<String, dynamic>? input}) => QueueItem(
        id: id, account: account, requestId: 'r1', requestCode: 'KV1-1', action: action, title: action,
        input: input ?? {'lines': [{'request_line': 'l1', 'qty': 10}]}, pendingPhotos: [],
        ctx: {'op_id': id, 'client_time': '2026-09-30T01:00:00Z'}, createdAt: at ?? DateTime(2026, 9, 30, 8));

    List<dynamic> argsOf(http.Request r) => jsonDecode(r.body) as List;

    test('should send at once with expected_version when online', () async {
      expect(await SyncQueue.instance.submit(item('receive_handover'), expectedVersion: 7), SubmitResult.sent);
      expect(SyncQueue.instance.pendingCount, 0);
      expect((argsOf(calls.single)[3] as Map)['expected_version'], 7);
    });

    test('should queue on network loss, predict locally, then sync WITHOUT expected_version', () async {
      server = (_) => throw const SocketException('no route');
      expect(await SyncQueue.instance.submit(item('receive_handover'), expectedVersion: 7), SubmitResult.queued);
      expect(SyncQueue.instance.pendingFor(account, 'r1'), hasLength(1));
      final cached = await OfflineStore.loadDetail(account, 'r1');
      expect(RequestDetail.fromJson(cached!.detail).driverActions, ['start_transit'], reason: 'làm tiếp được b10');

      // Có mạng lại
      final synced = <String>[];
      SyncQueue.instance.onSynced = (i) => synced.add(i.id);
      server = (_) => res({'data': {'status': 'handed_over'}, 'error': null, 'meta': {}}, 200);
      calls.clear();
      await SyncQueue.instance.kick();
      expect(SyncQueue.instance.pendingCount, 0);
      expect(synced, ['op-1']);
      final ctx = argsOf(calls.single)[3] as Map;
      expect(ctx.containsKey('expected_version'), isFalse);
      expect(ctx['op_id'], 'op-1', reason: 'cùng op_id — server không ghi 2 lần');
    });

    test('should keep b9 waiting for b8 and hold later steps of the same request in order', () async {
      server = (_) => throw const SocketException('offline');
      await SyncQueue.instance.submit(item('receive_handover', id: 'op-b9', at: DateTime(2026, 9, 30, 8)));
      await SyncQueue.instance.submit(item('start_transit', id: 'op-b10', at: DateTime(2026, 9, 30, 8, 5), input: {}));
      server = (req) {
        final action = argsOf(req)[1];
        return action == 'receive_handover'
            ? res({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': 'WAITING_COUNTERPART'}}, 400)
            : res({'data': {}, 'error': null}, 200);
      };
      calls.clear();
      await SyncQueue.instance.kick();
      expect(calls.map((r) => argsOf(r)[1]), ['receive_handover'], reason: 'b10 chờ b9');
      expect(SyncQueue.instance.pendingFor(account).map((i) => i.state), ['waiting', 'pending']);
    });

    test('should move a business rejection to the rejected list with its reason', () async {
      server = (_) => throw const SocketException('offline');
      await SyncQueue.instance.submit(item('start_transit', input: {}));
      server = (_) => res({'data': null,
        'error': {'code': 'EXECUTE_ERROR', 'message': 'INVALID_TRANSITION', 'details': ['Yêu cầu đã huỷ']}}, 400);
      await SyncQueue.instance.kick();
      expect(SyncQueue.instance.pendingCount, 0);
      final rejected = SyncQueue.instance.rejectedFor(account);
      expect(rejected, hasLength(1));
      await SyncQueue.instance.dismiss(rejected.single);
      expect(SyncQueue.instance.items, isEmpty);
    });

    test('should rethrow an immediate business error and NOT keep it (form shows errors as online)', () async {
      server = (_) => res({'data': null,
        'error': {'code': 'EXECUTE_ERROR', 'message': 'VALIDATION', 'details': ['Thiếu ảnh']}}, 400);
      await expectLater(SyncQueue.instance.submit(item('complete', input: {})),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'VALIDATION')));
      expect(SyncQueue.instance.items, isEmpty);
    });

    test('should persist the queue across restarts', () async {
      server = (_) => throw const SocketException('offline');
      await SyncQueue.instance.submit(item('start_transit', input: {}));
      SyncQueue.instance.resetForTest();
      await SyncQueue.instance.load();
      expect(SyncQueue.instance.pendingFor(account).single.action, 'start_transit');
    });
  });
}
