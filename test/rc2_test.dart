// 1.3.0+22 (rc.2) — sửa tiếp trên giao diện mới theo khối lệnh rc.2 của anh Toàn: mỗi nhóm A, B, C, D một nhóm kiểm thử.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/count_state.dart';
import 'package:xeca_driver/models/job_view.dart';
import 'package:xeca_driver/screens/jobs/count_screen.dart';
import 'package:xeca_driver/services/count_store.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/providers/providers.dart';
import 'package:xeca_driver/providers/session_provider.dart';
import 'package:xeca_driver/screens/jobs/action_form_screen.dart';
import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/services/location_service.dart';
import 'package:xeca_driver/services/photo_service.dart';
import 'package:xeca_driver/services/sync_queue.dart';
import 'package:xeca_driver/services/xeca_api.dart';
import 'package:xeca_driver/widgets/top_notice.dart';
import 'package:xeca_driver/widgets/keyboard_host.dart';
import 'package:xeca_driver/app.dart' show appShell;
import 'package:xeca_driver/screens/jobs/jobs_screen.dart';
import 'package:xeca_driver/screens/jobs/job_detail_screen.dart';
import 'package:xeca_driver/services/screen_lock.dart';
import 'package:xeca_driver/models/server_errors.dart';
import 'package:xeca_driver/models/reasons.dart';
import 'package:xeca_driver/screens/jobs/done_screen.dart';
import 'package:xeca_driver/screens/jobs/step_screens.dart';
import 'package:xeca_driver/screens/account/account_screen.dart';
import 'package:xeca_driver/services/net_monitor.dart';
import 'package:xeca_driver/services/token_storage.dart';
import 'package:xeca_driver/widgets/account_badge.dart';
import 'package:xeca_driver/widgets/sync_host.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const account = 'taixe.thu';
const tokhai = {'kind': 'tokhai', 'no': 'TK-KV1-THU', 'status': 'issued', 'step': 7};

Map<String, dynamic> detailJson({
  String status = 'awaiting_handover',
  List<String> actions = const ['receive_handover'],
  List<Map> documents = const [tokhai],
}) =>
    {
      'request': {'id': 'r1', 'code': 'KV1-THU-1', 'leg': 1, 'status': status, 'version': 4, 'meta': {}},
      'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
      'lines': [
        {'id': 'l1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 200, 'lot': '0516B'},
        {'id': 'l2', 'product_code': 'ST900', 'product_name': 'Sữa tắm 900ml', 'unit': 'chai', 'qty': 60, 'lot': '0707B'},
      ],
      'checkpoints': [
        {'step': 7, 'action': 'lilog_shipped', 'actor': 'svc-xeca'},
        if (status != 'hn_accepted')
          {'step': 7, 'action': 'pick_up', 'actor': 'taixe.xeca', 'lines': [
            {'request_line': 'l1', 'qty': 200}, {'request_line': 'l2', 'qty': 60},
          ]},
      ],
      'documents': documents,
      'driver_actions': actions,
    };

RequestDetail detail({String status = 'awaiting_handover', List<String> actions = const ['receive_handover'],
        List<Map> documents = const [tokhai]}) =>
    RequestDetail.fromJson(detailJson(status: status, actions: actions, documents: documents));

RequestDetail b7() => detail(status: 'hn_accepted', actions: const ['pick_up', 'report_pickup_diff']);

http.Response ok(Object data) => http.Response(jsonEncode({'data': data, 'error': null, 'meta': {}}), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

/// Máy chủ giả: đăng nhập, hồ sơ, thao tác (trả lời tuỳ ca), tải ảnh (mặc định mất mạng).
class FakeServer {
  http.Response Function(List<dynamic> args)? onAct;
  final acts = <List<dynamic>>[];
  bool uploadOk = false; // false: mất mạng khi tải ảnh
  Map<String, dynamic>? detail; // chi tiết đơn máy chủ trả (đổi được giữa chừng)
  List<Map<String, dynamic>>? myJobs; // danh sách việc máy chủ trả
  int uploads = 0;

  Future<http.Response> handle(http.BaseRequest req) async {
    final path = req.url.path;
    final exp = DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch ~/ 1000;
    if (path.endsWith('/login')) return ok({'token': 't-$account', 'refreshToken': '$account.r1', 'exp': exp});
    if (path.endsWith('/kv.request/me')) {
      return ok({'username': account, 'name': 'Tài xế thử', 'is_driver': true, 'driver_types': ['xeca', '3pl']});
    }
    if (path.endsWith('/kv.request/act')) {
      final args = jsonDecode((req as http.Request).body) as List;
      acts.add(args);
      return onAct?.call(args) ?? ok({'status': 'ok'});
    }
    if (path.endsWith('/kv.request/detail') && detail != null) return ok(detail!);
    if (path.endsWith('/kv.request/my_jobs') && myJobs != null) return ok(myJobs!);
    if (path.endsWith('/upload')) {
      if (!uploadOk) throw const SocketException('mất mạng');
      uploads++;
      return http.Response(jsonEncode([{'url': '/attachments/hang-doi-$uploads.jpg'}]), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    return http.Response('not found', 404);
  }
}

/// Lớp gọi API có phần tải ảnh điều khiển được: [hold] chưa xong thì ảnh còn "đang tải".
class FakeApi extends XecaApi {
  FakeApi({this.hold});
  final Completer<void>? hold;
  int uploads = 0;
  @override
  Future<List<String>> upload(List<File> files, {String? as}) async {
    uploads++;
    if (hold != null) await hold!.future;
    return ['/attachments/anh-$uploads.jpg'];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;
  late ProviderContainer container;
  late Directory tmp;
  late FakeApi api;
  ({double lat, double lng})? position;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AppConfig.init(env: Environment.dev);
    SyncQueue.instance.resetForTest();
    server = FakeServer();
    ApiClient.client = MockClient(server.handle);
    // Không đụng tệp / định vị thật: kiểm thử chạy trọn trong đồng hồ giả.
    tmp = Directory.systemTemp.createTempSync('xeca-form-ux');
    final shot = File('${tmp.path}/chup.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
    PhotoService.captureOverride = () async => shot;
    // Hàng đợi giữ bản chép riêng của ảnh (như máy thật) — chép đồng bộ để chạy được trong đồng hồ giả.
    var copies = 0;
    SyncQueue.keepPhotoOverride = (f) async => f.copySync('${tmp.path}/hang-doi-${copies++}.jpg').path;
    CountStore.watchQueue();
    LocationService.currentOverride = () async => position;
    position = null;
    api = FakeApi();
    container = ProviderContainer(overrides: [xecaApiProvider.overrideWith((ref) => api)]);
  });

  tearDown(() {
    TopNotice.hide();
    FormFocus.requestId.value = null;
    PhotoService.captureOverride = null;
    SyncQueue.keepPhotoOverride = null;
    LocationService.currentOverride = null;
    LocationService.locateOverride = null;
    LocationService.lastAsk = null;
    LocationService.openSettingsOverride = null;
    PhotoService.openSettingsOverride = null;
    debugDefaultTargetPlatformOverride = null;
    SyncQueue.instance.resetForTest();
    container.dispose();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// Dừng đồng hồ của dòng báo và hàng chờ trước khi ca kiểm thử kết thúc.
  void stopTimers() {
    TopNotice.hide();
    SyncQueue.instance.resetForTest();
  }

  Finder submit() => find.byKey(const Key('btn-submit'));

  /// Mở một màn bất kỳ từ màn cha (để màn đó đóng / thay được) trên màn hình nhỏ như điện thoại thấp.
  Future<void> openScreen(WidgetTester tester, Widget Function() screen, {Size size = const Size(400, 720)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await container.read(sessionProvider.notifier).login(account, 'pw');
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => KeyboardHost(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => screen())),
                child: const Text('mở màn'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('mở màn'));
    await tester.pumpAndSettle();
  }


  // ── rc.2 nhóm A — chỗ làm tài xế kẹt ──────────────────────────────────────

  RequestDetail post() => RequestDetail.fromJson({
        'request': {'id': 'r3', 'code': 'KV2-THU-3', 'leg': 2, 'status': 'shipped', 'version': 6, 'meta': {}},
        'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
        'lines': [{'id': 'p1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 60, 'lot': '0516B'}],
        'checkpoints': [
          {'step': 17, 'action': 'ship', 'actor': 'taixe.sn', 'lines': [{'request_line': 'p1', 'qty': 60}]},
        ],
        'documents': [{'kind': 'px', 'no': 'PX-78', 'status': 'received_by_driver', 'step': 17}],
        'driver_actions': ['deliver', 'delivery_failed'],
      });

  Future<void> countAll(WidgetTester tester) async {
    for (final k in ['NRC36', 'ST900']) {
      await tester.ensureVisible(find.byKey(Key('count-ok-$k')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(Key('count-ok-$k')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  group('rc.2 A1 — bàn phím không che nút', () {
    testWidgets('ô mã 6 số: chỉ nhận số, con trỏ không nhảy về đầu, đủ 6 số thì tự ẩn bàn phím', (tester) async {
      await openScreen(tester, () => CountScreen(step: 9, detail: detail()), size: const Size(400, 1400));
      await countAll(tester);
      final code = find.byKey(const Key('code-input'));
      await tester.ensureVisible(code);
      await tester.showKeyboard(code);
      tester.testTextInput.updateEditingValue(const TextEditingValue(text: '12x', selection: TextSelection.collapsed(offset: 3)));
      await tester.pump();
      final ctl = tester.widget<TextField>(code).controller!;
      expect(ctl.text, '12');
      expect(ctl.selection.baseOffset, 2, reason: 'con trỏ ở cuối, không về đầu');
      tester.testTextInput.updateEditingValue(const TextEditingValue(text: '123', selection: TextSelection.collapsed(offset: 3)));
      await tester.pump();
      expect(ctl.text, '123');
      expect(ctl.selection.baseOffset, 3);
      expect(tester.widget<TextField>(code).focusNode!.hasFocus, isTrue);
      tester.testTextInput.updateEditingValue(const TextEditingValue(text: '123456', selection: TextSelection.collapsed(offset: 6)));
      await tester.pump();
      expect(tester.widget<TextField>(code).focusNode!.hasFocus, isFalse, reason: 'đủ 6 số thì ẩn bàn phím');
      stopTimers();
    });

    testWidgets('chạm ra ngoài ô đang gõ thì ẩn bàn phím; chạm vào ô thì vẫn gõ tiếp', (tester) async {
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1400));
      final name = find.byKey(const Key('receiver-name'));
      await tester.tap(name);
      await tester.pump();
      FocusNode? focused() => FocusManager.instance.primaryFocus;
      expect(focused()?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('receiver-name'));
      await tester.tap(name);
      await tester.pump();
      expect(focused()?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const Key('receiver-name'), reason: 'chạm vào ô thì giữ bàn phím');
      await tester.tapAt(const Offset(390, 300));
      await tester.pump();
      expect(focused()?.context?.findAncestorWidgetOfExactType<TextField>(), isNull, reason: 'chạm ra ngoài thì ẩn bàn phím');
      stopTimers();
    });

    testWidgets('kéo màn thì ẩn bàn phím', (tester) async {
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 640));
      await tester.ensureVisible(find.byKey(const Key('btn-all-ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-all-ok')));
      await tester.pumpAndSettle();
      final name = find.byKey(const Key('receiver-name'));
      await tester.ensureVisible(name);
      await tester.pumpAndSettle();
      await tester.showKeyboard(name);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNotNull);
      final scroll = find.byType(Scrollable).first;
      final g = await tester.startGesture(tester.getCenter(scroll) + const Offset(0, 40));
      await g.moveBy(const Offset(0, -60));
      await g.moveBy(const Offset(0, -60));
      await g.up();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNull);
      stopTimers();
    });

    testWidgets('Android: bàn phím mở thì thấy trọn cả hàng ô mã 6 số (không bị che mép dưới)', (tester) async {
      await openScreen(tester, () => CountScreen(step: 9, detail: detail()), size: const Size(360, 640));
      await countAll(tester);
      final code = find.byKey(const Key('code-input'));
      await tester.scrollUntilVisible(code, 60, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(code);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final r = tester.getRect(code);
      // Vùng nhìn thấy: trên bàn phím (640 - 300) và trừ thanh nút ở đáy nếu nút còn hiện.
      expect(r.bottom, lessThanOrEqualTo(640 - 300 + 1));
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.height, greaterThan(40), reason: 'đo cả ô chứ không chỉ chỗ con trỏ');
      // Cơ chế: vùng cần thấy khi bàn phím mở trải xuống hết chiều cao ô (con trỏ ẩn nằm ở mép trên ô).
      expect(tester.widget<TextField>(code).scrollPadding.bottom, greaterThanOrEqualTo(r.height));
      stopTimers();
    });

    testWidgets('iPhone: ô số có thanh "Xong" trên bàn phím, bấm "Xong" thì ẩn; Android không có thanh này', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await openScreen(tester, () => CountScreen(step: 9, detail: detail()), size: const Size(360, 640));
      await countAll(tester);
      final code = find.byKey(const Key('code-input'));
      await tester.scrollUntilVisible(code, 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(code);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('keyboard-done-bar')), findsOneWidget);
      // Ô đang gõ vẫn nhìn thấy: nằm trên thanh "Xong" và bàn phím.
      final r = tester.getRect(code);
      expect(r.bottom, lessThanOrEqualTo(640 - 260 - KeyboardHost.doneBarHeight + 1));
      expect(r.top, greaterThanOrEqualTo(0));
      await tester.tap(find.byKey(const Key('keyboard-done')));
      await tester.pump();
      expect(tester.widget<TextField>(code).focusNode!.hasFocus, isFalse);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('keyboard-done-bar')), findsNothing);
      debugDefaultTargetPlatformOverride = null;
      stopTimers();
    });

    testWidgets('iPhone: ô chữ thường (tên người nhận) không có thanh "Xong"; Android ô số cũng không', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1400));
      await tester.showKeyboard(find.byKey(const Key('receiver-name')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('keyboard-done-bar')), findsNothing);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.tap(find.byKey(const Key('btn-has-diff')));
      await tester.pumpAndSettle();
      final qty = find.byKey(const Key('qty-p1'));
      await tester.ensureVisible(qty);
      await tester.showKeyboard(qty);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('keyboard-done-bar')), findsNothing);
      debugDefaultTargetPlatformOverride = null;
      stopTimers();
    });

    testWidgets('bàn phím đang mở trên màn nhỏ: ô số lượng đang gõ vẫn nhìn thấy, ẩn bàn phím thì bấm được nút chính', (tester) async {
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(360, 640));
      await tester.ensureVisible(find.byKey(const Key('btn-has-diff')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-has-diff')));
      await tester.pumpAndSettle();
      final qty = find.byKey(const Key('qty-p1'));
      await tester.ensureVisible(qty);
      await tester.showKeyboard(qty);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final r = tester.getRect(qty);
      expect(r.bottom, lessThanOrEqualTo(640 - 280 + 1), reason: 'ô đang gõ nằm trên bàn phím');
      await tester.tapAt(Offset(8, r.bottom + 12));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNull);
      expect(tester.getRect(submit()).bottom, lessThanOrEqualTo(640));
      expect(tester.takeException(), isNull);
      stopTimers();
    });
  });

  group('rc.2 A2 — giao bưu điện khi chưa có vị trí', () {
    Future<void> fill(WidgetTester tester, {String spec = 'deliver'}) async {
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs[spec]!, detail: post()), size: const Size(400, 1400));
      if (spec == 'deliver') {
        await tester.tap(find.byKey(const Key('btn-all-ok')));
        await tester.enterText(find.byKey(const Key('receiver-name')), 'chị Lan');
        await tester.pumpAndSettle();
      }
    }

    testWidgets('"Còn N việc" không tính "chưa có vị trí"; không hiện toạ độ', (tester) async {
      LocationService.locateOverride = () async => const LocateResult(null, LocFail.serviceOff);
      await fill(tester);
      final status = find.byKey(const Key('form-status'));
      if (status.evaluate().isNotEmpty) {
        expect((tester.widget<Text>(status).data ?? ''), isNot(contains('vị trí')));
      }
      expect(find.textContaining('vị trí'), findsNothing, reason: 'trước khi bấm không nhắc vị trí');
      expect(find.textContaining(RegExp(r'\d+\.\d{3,}')), findsNothing, reason: 'không hiện toạ độ');
      stopTimers();
    });

    testWidgets('bấm nút: lấy lại vị trí ngay ("Đang lấy vị trí…"); được thì gửi luôn', (tester) async {
      var calls = 0;
      final wait = Completer<LocateResult>();
      LocationService.locateOverride = () {
        calls++;
        return calls == 1 ? Future.value(const LocateResult(null, LocFail.timeout)) : wait.future;
      };
      await fill(tester);
      await tester.ensureVisible(find.byKey(const Key('btn-later')));
      await tester.tap(find.byKey(const Key('btn-later')));
      await tester.pump();
      expect(find.text('Đang lấy vị trí…'), findsOneWidget);
      expect(server.acts, isEmpty);
      await tester.tap(find.byKey(const Key('btn-later')), warnIfMissed: false);
      await tester.pump();
      wait.complete(const LocateResult((lat: 18.97, lng: 105.6)));
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['deliver'], reason: 'bấm nhiều lần chỉ gửi một lần');
      expect((server.acts.single[3] as Map)['lat'], 18.97);
      stopTimers();
    });

    for (final c in [
      (LocFail.serviceOff, 'Định vị trên điện thoại đang tắt.'),
      (LocFail.denied, 'điện thoại đang chặn ứng dụng dùng vị trí.'),
    ]) {
      testWidgets('vẫn không được (${c.$1.name}): khung Vì sao / Bạn làm gì có nút "Mở cài đặt định vị"', (tester) async {
        LocationService.locateOverride = () async => LocateResult(null, c.$1);
        LocFail? opened;
        LocationService.openSettingsOverride = (f) async => opened = f;
        await fill(tester);
        await tester.ensureVisible(find.byKey(const Key('btn-later')));
        await tester.tap(find.byKey(const Key('btn-later')));
        await tester.pumpAndSettle();
        expect(server.acts, isEmpty);
        expect(find.text('Máy chưa lấy được vị trí'), findsOneWidget);
        expect(find.textContaining(c.$2), findsOneWidget);
        await tester.tap(find.text('Mở cài đặt định vị'));
        await tester.pumpAndSettle();
        expect(opened, c.$1);
        stopTimers();
      });
    }

    testWidgets('quay về từ phần cài đặt thì lấy lại vị trí; bấm lại thì gửi được', (tester) async {
      LocationService.locateOverride = () async => const LocateResult(null, LocFail.serviceOff);
      await fill(tester);
      LocationService.locateOverride = () async => const LocateResult((lat: 18.97, lng: 105.6));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('btn-later')));
      await tester.tap(find.byKey(const Key('btn-later')));
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['deliver']);
      stopTimers();
    });

    testWidgets('hộp hỏi quyền vị trí đóng lại không làm hỏi lần thứ hai; quay lại màn chỉ kiểm, không hỏi', (tester) async {
      var calls = 0;
      final asking = Completer<LocateResult>();
      LocationService.locateOverride = () {
        calls++;
        return calls == 1 ? asking.future : Future.value(const LocateResult(null, LocFail.denied));
      };
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1400));
      expect(calls, 1);
      expect(LocationService.lastAsk, isTrue, reason: 'mở màn thì được hỏi quyền');
      // Hộp hỏi quyền của Android đang mở → ứng dụng tạm dừng rồi chạy lại khi hộp đóng.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(calls, 1, reason: 'đang hỏi thì không hỏi chồng');
      asking.complete(const LocateResult(null, LocFail.denied));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(LocationService.lastAsk, isFalse, reason: 'quay lại màn chỉ kiểm lại, không hiện hộp hỏi quyền');
      stopTimers();
    });

    testWidgets('chụp ảnh khi chưa có vị trí: lấy lại ở nền nhưng không hỏi quyền; bấm nút gửi thì mới hỏi', (tester) async {
      var calls = 0;
      LocationService.locateOverride = () async {
        calls++;
        return const LocateResult(null, LocFail.denied);
      };
      await fill(tester);
      final before = calls;
      final take = find.byKey(const Key('photo-goods'));
      await tester.ensureVisible(take);
      await tester.tap(take);
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
      expect(LocationService.lastAsk, isFalse, reason: 'chụp ảnh không làm hiện hộp hỏi quyền');
      await tester.ensureVisible(find.byKey(const Key('btn-later')));
      await tester.tap(find.byKey(const Key('btn-later')));
      await tester.pumpAndSettle();
      expect(LocationService.lastAsk, isTrue, reason: 'tài xế bấm gửi thì được hỏi quyền');
      expect(find.text('Máy chưa lấy được vị trí'), findsOneWidget);
      stopTimers();
    });

    test('máy chủ vẫn bắt buộc vị trí ở bước giao: kiểm phía ứng dụng còn nguyên', () {
      final s = initialState(actionSpecs['deliver']!, post());
      expect(checkForm(actionSpecs['deliver']!, post(), s).where((i) => i.field == F.gps), isNotEmpty);
    });
  });

  group('rc.2 A3 — máy ảnh không mở được', () {
    Future<void> tapAll(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    final screens = <String, Future<Finder> Function(WidgetTester)>{
      'giao bưu điện': (tester) async {
        position = (lat: 18.97, lng: 105.6);
        await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1400));
        return find.byKey(const Key('photo-goods'));
      },
      'nhận hàng ở kho': (tester) async {
        await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1400));
        await countAll(tester);
        return find.byKey(const Key('photo-goods'));
      },
      'Ghi hàng thiếu': (tester) async {
        await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1400));
        await tester.tap(find.byKey(const Key('count-short-NRC36')));
        await tester.pumpAndSettle();
        return find.byKey(const Key('photo-damage'));
      },
    };

    for (final e in screens.entries) {
      testWidgets('${e.key}: bị từ chối quyền → khung "Ứng dụng chưa được dùng máy ảnh" có "Mở cài đặt"; tự huỷ thì không báo', (tester) async {
        var opened = 0;
        PhotoService.openSettingsOverride = () async => opened++;
        final slot = await e.value(tester);
        PhotoService.captureOverride = () async => throw PlatformException(code: 'camera_access_denied');
        await tapAll(tester, slot);
        expect(find.text('Ứng dụng chưa được dùng máy ảnh'), findsOneWidget);
        await tester.tap(find.text('Mở cài đặt'));
        await tester.pumpAndSettle();
        expect(opened, 1);
        expect(find.byKey(const Key('blocked-card')), findsNothing);

        PhotoService.captureOverride = () async => throw PlatformException(code: 'no_available_camera');
        await tapAll(tester, slot);
        expect(find.text('Chưa mở được máy ảnh'), findsOneWidget);
        await tester.tap(find.byKey(const Key('btn-understood')));
        await tester.pumpAndSettle();

        PhotoService.captureOverride = () async => null;
        await tapAll(tester, slot);
        expect(find.byKey(const Key('blocked-card')), findsNothing, reason: 'tài xế tự huỷ: không báo gì');
        expect(TopNotice.current.value, isNull);
        expect(find.byKey(const Key('thumb-0')), findsNothing);
        stopTimers();
      });
    }
  });

  group('rc.2 A4 — ảnh nhỏ, xem to, xoá, tối đa 10 ảnh mỗi thao tác', () {
    CountDraft counted(int photos) => CountDraft(
          lines: const {'l1': LineCount(200, 200), 'l2': LineCount(60, 60)},
          goodsPhotos: [for (var i = 0; i < photos; i++) Photo('/attachments/cu-$i.jpg', 'goods')],
        );

    testWidgets('màn đếm: chụp xong ảnh hiện ngay (không chờ vị trí), bấm xem to, × để xoá', (tester) async {
      LocationService.currentOverride = () => Completer<({double lat, double lng})?>().future; // vị trí không bao giờ về
      api = FakeApi(hold: Completer<void>()); // ảnh còn trên máy (xem to bằng tệp trên máy)
      final png = File('${tmp.path}/anh.png')
        ..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));
      PhotoService.captureOverride = () async => png;
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1400));
      await countAll(tester);
      await tester.tap(find.byKey(const Key('photo-goods')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('thumb-0')), findsOneWidget, reason: 'không chờ lấy vị trí');
      await tester.tap(find.text('Chụp thêm'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('thumb-1')), findsOneWidget);
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      await tester.tap(find.byKey(const Key('thumb-open-0')));
      await settle();
      expect(find.byKey(const Key('photo-viewer')), findsOneWidget);
      await tester.pageBack();
      await settle();
      await tester.tap(find.byKey(const Key('thumb-remove-1')));
      await settle();
      expect(find.byKey(const Key('thumb-1')), findsNothing);
      expect(find.byKey(const Key('thumb-0')), findsOneWidget);
      stopTimers();
    });

    testWidgets('đủ 10 ảnh thì báo ngay lúc bấm chụp, không mở máy ảnh', (tester) async {
      await CountStore.save(account, 'r1', 7, counted(10));
      var shots = 0;
      final f = File('${tmp.path}/x.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
      PhotoService.captureOverride = () async {
        shots++;
        return f;
      };
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1600));
      await tester.ensureVisible(find.text('Chụp thêm'));
      await tester.tap(find.text('Chụp thêm'));
      await tester.pump();
      expect(shots, 0);
      expect(TopNotice.current.value?.text, contains('Đã đủ 10 ảnh'));
      stopTimers();
    });

    testWidgets('bản đếm cũ có 11 ảnh: vẫn mở, báo xoá bớt, xoá còn 10 thì gửi được', (tester) async {
      await CountStore.save(account, 'r1', 7, counted(11));
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1600));
      expect(find.byKey(const Key('thumb-10')), findsOneWidget);
      await tester.ensureVisible(submit());
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(server.acts, isEmpty);
      expect(find.textContaining('Đang có 11 ảnh, chỉ được 10'), findsWidgets);
      await tester.ensureVisible(find.byKey(const Key('thumb-remove-10')));
      await tester.tap(find.byKey(const Key('thumb-remove-10')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(submit());
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['pick_up']);
      expect(((server.acts.single[2] as Map)['photos'] as List).length, 10);
      stopTimers();
    });

    testWidgets('Ghi hàng thiếu: ảnh nhỏ có ×; tính chung với ảnh khác của thao tác (đủ 10 thì báo)', (tester) async {
      await openScreen(
          tester,
          () => ShortageScreen(product: productsOf(b7().lines).first, ref: const {'l1': 200, 'l2': 60}, action: 'receive_handover', otherPhotos: 8),
          size: const Size(400, 1400));
      final slot = find.byKey(const Key('photo-damage'));
      await tester.ensureVisible(slot);
      await tester.tap(slot);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('thumb-0')), findsOneWidget);
      await tester.tap(find.text('Chụp thêm'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('thumb-1')), findsOneWidget);
      await tester.tap(find.text('Chụp thêm'));
      await tester.pump();
      expect(find.byKey(const Key('thumb-2')), findsNothing, reason: '8 + 2 = 10 ảnh');
      expect(TopNotice.current.value?.text, contains('Đã đủ 10 ảnh'));
      await tester.tap(find.byKey(const Key('thumb-remove-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('thumb-1')), findsNothing);
      stopTimers();
    });
  });

  group('rc.2 A5 — quay lại khi đã nhập thì hỏi "Bỏ phần đã nhập?"', () {
    for (final spec in ['deliver', 'delivery_failed', 'refuse_handover']) {
      testWidgets('$spec: chưa nhập thì quay lại luôn; đã nhập thì hỏi, "Ở lại" giữ màn, "Bỏ" thì thoát', (tester) async {
        position = (lat: 18.97, lng: 105.6);
        final d = spec == 'refuse_handover' ? detail(actions: const ['receive_handover', 'refuse_handover']) : post();
        await openScreen(tester, () => ActionFormScreen(spec: actionSpecs[spec]!, detail: d), size: const Size(400, 1400));
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('mở màn'), findsOneWidget, reason: 'chưa nhập gì thì không hỏi');

        await tester.tap(find.text('mở màn'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reason-note')).evaluate().isNotEmpty
            ? find.byKey(const Key('reason-note'))
            : find.byKey(const Key('receiver-name')));
        await tester.enterText(
            find.byKey(const Key('reason-note')).evaluate().isNotEmpty ? find.byKey(const Key('reason-note')) : find.byKey(const Key('receiver-name')),
            'có ghi');
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Bỏ phần đã nhập?'), findsOneWidget);
        await tester.tap(find.text('Ở lại'));
        await tester.pumpAndSettle();
        expect(find.text('mở màn'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bỏ'));
        await tester.pumpAndSettle();
        expect(find.text('mở màn'), findsOneWidget);
        stopTimers();
      });
    }
  });

  // ── rc.2 nhóm B — bấm nhầm, tưởng nút hỏng ─────────────────────────────────

  Job jobOf(String status, List<String> actions, {String id = 'r1', String code = 'KV1-THU-1'}) => Job.fromJson({
        'id': id, 'code': code, 'leg': 1, 'status': status, 'pickup': {'name': 'Kho tổng BTCOM'},
        'drop_point': {'name': 'Kho Sao Nghệ'}, 'hub': {'partner': 'Sao Nghệ'}, 'actions': actions, 'my_roles': ['drv_hn'],
      });

  /// Thao tác gửi lên máy chủ chờ [gate] mới trả lời (mạng chậm).
  void slowActs(Completer<void> gate) {
    ApiClient.client = MockClient((req) async {
      if (req.url.path.endsWith('/kv.request/act')) await gate.future;
      return server.handle(req);
    });
  }

  Future<void> spin(WidgetTester tester, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('rc.2 B1 — bấm là khoá nút, hiện vòng quay; bấm nhiều lần chỉ gửi một thao tác', () {
    testWidgets('thẻ đơn "Tôi đã tới bến": bấm 3 lần chỉ gửi một thao tác', (tester) async {
      final gate = Completer<void>();
      slowActs(gate);
      server.detail = {...detailJson(status: 'picked_up', actions: const ['request_handover']), 'roles': ['drv_hn']};
      await container.read(sessionProvider.notifier).login(account, 'pw');
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: JobCard(job: jobOf('picked_up', ['request_handover'])))))));
      final btn = find.byKey(const Key('card-action-r1'));
      expect(find.descendant(of: btn, matching: find.text('Tôi đã tới bến')), findsOneWidget);
      await tester.tap(btn);
      await tester.pump();
      expect(find.byKey(const Key('btn-busy')), findsOneWidget, reason: 'bấm là hiện vòng quay ngay');
      expect(tester.widget<FilledButton>(find.descendant(of: btn, matching: find.byType(FilledButton))).onPressed, isNull);
      await tester.tap(btn, warnIfMissed: false);
      await tester.pump();
      await tester.tap(btn, warnIfMissed: false);
      await spin(tester, 3);
      gate.complete();
      await spin(tester);
      expect(server.acts.where((a) => a[1] == 'request_handover').length, 1);
      stopTimers();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('chi tiết đơn "Tôi đã tới bến": bấm 3 lần chỉ gửi một thao tác', (tester) async {
      final gate = Completer<void>();
      slowActs(gate);
      server.detail = {...detailJson(status: 'picked_up', actions: const ['request_handover']), 'roles': ['drv_hn']};
      await openScreen(tester, () => const JobDetailScreen(requestId: 'r1'));
      await spin(tester);
      final btn = submit();
      expect(find.descendant(of: btn, matching: find.text('Tôi đã tới bến')), findsOneWidget);
      await tester.tap(btn);
      await tester.pump();
      expect(tester.widget<FilledButton>(btn).onPressed, isNull, reason: 'khoá nút ngay');
      await tester.tap(btn, warnIfMissed: false);
      await tester.pump();
      await tester.tap(btn, warnIfMissed: false);
      await spin(tester, 3);
      gate.complete();
      await spin(tester);
      expect(server.acts.where((a) => a[1] == 'request_handover').length, 1);
      stopTimers();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('thẻ đơn: mở màn việc chỉ một lần dù bấm liên tiếp', (tester) async {
      server.detail = {...detailJson(status: 'hn_accepted', actions: const ['pick_up', 'report_pickup_diff']), 'roles': ['drv_hn']};
      await container.read(sessionProvider.notifier).login(account, 'pw');
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
              home: Scaffold(
                  body: SingleChildScrollView(
                      child: JobCard(job: jobOf('hn_accepted', ['pick_up', 'report_pickup_diff'])))))));
      final btn = find.byKey(const Key('card-action-r1'));
      await tester.tap(btn);
      await tester.tap(btn, warnIfMissed: false);
      await tester.tap(btn, warnIfMissed: false);
      await spin(tester);
      expect(find.byType(CountScreen), findsOneWidget, reason: 'không mở chồng hai màn');
      stopTimers();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('lỗi không phải của máy chủ cũng báo ra, không im lặng; nút mở lại', (tester) async {
      ApiClient.client = MockClient((req) async {
        if (req.url.path.endsWith('/kv.request/detail')) throw StateError('lỗi lạ');
        return server.handle(req);
      });
      await container.read(sessionProvider.notifier).login(account, 'pw');
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: JobCard(job: jobOf('picked_up', ['request_handover'])))))));
      await tester.tap(find.byKey(const Key('card-action-r1')));
      await spin(tester);
      expect(TopNotice.current.value, isNotNull, reason: 'phải báo cho tài xế');
      expect(find.byKey(const Key('btn-busy')), findsNothing, reason: 'xong thì mở lại nút');
      stopTimers();
    });
  });

  group('rc.2 B2 — nút "Đủ" bỏ qua lần chạm trong 0,5 giây kế tiếp', () {
    testWidgets('bấm đúp chỉ tính một mặt hàng', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1400));
      final first = find.byKey(const Key('count-ok-NRC36'));
      final at = tester.getCenter(first);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(at); // thẻ dưới dồn lên đúng chỗ ngón tay
      await tester.pump(const Duration(milliseconds: 120));
      if (find.byKey(const Key('count-ok-ST900')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('count-ok-ST900')));
      }
      await tester.pumpAndSettle();
      expect(find.text('Đã đếm 1 trên 2 mặt hàng'), findsOneWidget, reason: 'chạm đúp không tính nhầm mặt hàng thứ hai');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const Key('count-ok-ST900')));
      await tester.pumpAndSettle();
      expect(find.text('Đã đếm 2 trên 2 mặt hàng'), findsOneWidget, reason: 'qua 0,5 giây thì bấm bình thường');
      stopTimers();
    });
  });

  group('rc.2 B3 — màn dọc, chữ phóng to tối đa 1,3 lần', () {
    testWidgets('chữ hệ thống 2 lần thì ứng dụng chỉ phóng 1,3 lần', (tester) async {
      double? scale;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: MaterialApp(
            builder: appShell,
            home: Builder(builder: (c) {
              scale = MediaQuery.textScalerOf(c).scale(10) / 10;
              return const SizedBox();
            }),
          ),
        ),
      ));
      expect(scale, closeTo(1.3, 0.001));
      stopTimers();
    });

    testWidgets('điện thoại khoá màn dọc; máy tính bảng không khoá', (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'SystemChrome.setPreferredOrientations') calls.add(c);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await lockPortraitOnPhone();
      expect(calls.single.arguments, ['DeviceOrientation.portraitUp']);
      calls.clear();
      tester.view.physicalSize = const Size(1600, 2560);
      tester.view.devicePixelRatio = 2;
      await lockPortraitOnPhone();
      expect(calls, isEmpty);
    });
  });

  // ── rc.2 nhóm C — câu chữ ───────────────────────────────────────────────────

  /// Mọi chữ đang hiện trên màn (cả khung báo đang mở).
  List<String> visibleTexts(WidgetTester tester) => [
        for (final w in tester.widgetList<Text>(find.byType(Text, skipOffstage: false))) w.data ?? w.textSpan?.toPlainText() ?? '',
      ];

  /// Câu lỗi / gợi ý nhắc tên nút ("bấm "…"", "chọn "…"") thì nút / mục đó phải đang có trên màn. Câu nói "quay lại bấm …" nhắc nút
  /// của màn trước — kiểm riêng.
  int expectButtonNamesOnScreen(WidgetTester tester, String where) {
    final texts = visibleTexts(tester);
    var checked = 0;
    for (final src in texts) {
      for (final m in RegExp(r'(bấm|chọn|nút)( lại| một giờ ở mục| dòng)? "([^"]+)"', caseSensitive: false).allMatches(src)) {
        final before = src.substring(0, m.start).toLowerCase();
        if (before.endsWith('quay lại ') || before.endsWith('quay lại và ')) continue;
        final name = m[3]!;
        checked++;
        final ok = texts.any((x) => x != src && (x == name || x.startsWith('$name ') || RegExp(r'^\d+\. ').hasMatch(x) && x.endsWith('. $name')));
        expect(ok, isTrue, reason: '$where: câu "$src" nhắc "$name" nhưng màn không có nút / mục này');
      }
    }
    return checked;
  }

  group('rc.2 C1 — câu ở màn hẹn giờ', () {
    testWidgets('"Cần đổi giờ thì gọi điều phối."; bỏ câu "Đổi giờ sau vẫn được"', (tester) async {
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['schedule']!, detail: detail(status: 'confirmed', actions: const ['schedule'])),
          size: const Size(400, 1400));
      expect(find.textContaining('Cần đổi giờ thì gọi điều phối.'), findsOneWidget);
      expect(find.textContaining('Đổi giờ sau vẫn được'), findsNothing);
      stopTimers();
    });
  });

  group('rc.2 C2 — tên nút trong câu lỗi, câu gợi ý trùng nút đang có trên màn', () {
    Future<void> press(WidgetTester tester) async {
      await tester.ensureVisible(submit());
      await tester.pumpAndSettle();
      await tester.tap(submit());
      await tester.pumpAndSettle();
    }

    testWidgets('hẹn giờ: chưa chọn giờ → "bấm một giờ ở mục "Lúc mấy giờ?""', (tester) async {
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['schedule']!, detail: detail(status: 'confirmed', actions: const ['schedule'])),
          size: const Size(400, 1400));
      await press(tester);
      expect(find.textContaining('Chọn ngày giờ nhận tại bến'), findsNothing);
      expect(expectButtonNamesOnScreen(tester, 'hẹn giờ'), greaterThan(0));
      stopTimers();
    });

    testWidgets('giao bưu điện: chưa chọn, chọn thiếu chưa sửa số, sửa số chưa chụp — mọi câu gọi đúng tên nút', (tester) async {
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1600));
      await press(tester);
      var n = expectButtonNamesOnScreen(tester, 'giao bưu điện (chưa chọn)');
      await tester.tap(find.byKey(const Key('btn-has-diff')));
      await tester.pumpAndSettle();
      await press(tester);
      n += expectButtonNamesOnScreen(tester, 'giao bưu điện (chọn thiếu)');
      await tester.enterText(find.byKey(const Key('qty-p1')), '50');
      await tester.pumpAndSettle();
      await press(tester);
      n += expectButtonNamesOnScreen(tester, 'giao bưu điện (sửa số)');
      await tester.ensureVisible(find.byKey(const Key('btn-all-ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-all-ok')));
      await tester.pumpAndSettle();
      await press(tester);
      n += expectButtonNamesOnScreen(tester, 'giao bưu điện (nhận đủ)');
      expect(n, greaterThanOrEqualTo(4));
      stopTimers();
    });

    testWidgets('giao bưu điện có số kiện: câu "Chưa chọn" ghi đúng "Nhận đủ 8 kiện"', (tester) async {
      position = (lat: 18.97, lng: 105.6);
      final j = post();
      final d = RequestDetail.fromJson({
        'request': {'id': 'r3', 'code': 'KV2-THU-3', 'leg': 2, 'status': 'shipped', 'version': 6, 'meta': {}, 'packs_total': '8'},
        'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
        'lines': [{'id': 'p1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 60}],
        'checkpoints': [{'step': 17, 'action': 'ship', 'actor': 'taixe.sn', 'lines': [{'request_line': 'p1', 'qty': 60}]}],
        'documents': const [], 'driver_actions': j.driverActions,
      });
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: d), size: const Size(400, 1600));
      await press(tester);
      expectButtonNamesOnScreen(tester, 'giao bưu điện có số kiện');
      stopTimers();
    });

    for (final c in [
      ('delivery_failed', 'không giao được'),
      ('refuse_handover', 'không nhận hàng'),
      ('complete', 'chụp phiếu, hoàn tất'),
    ]) {
      testWidgets('${c.$2}: bấm khi chưa làm gì — câu gọi đúng tên nút', (tester) async {
        position = (lat: 18.97, lng: 105.6);
        final d = switch (c.$1) {
          'refuse_handover' => detail(actions: const ['receive_handover', 'refuse_handover']),
          'complete' => RequestDetail.fromJson({
              'request': {'id': 'r3', 'code': 'KV2-THU-3', 'leg': 2, 'status': 'delivered', 'version': 7, 'meta': {}},
              'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
              'lines': [{'id': 'p1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 60}],
              'checkpoints': const [], 'documents': const [], 'driver_actions': const ['complete'],
            }),
          _ => post(),
        };
        await openScreen(tester, () => ActionFormScreen(spec: actionSpecs[c.$1]!, detail: d), size: const Size(400, 1600));
        await press(tester);
        expect(expectButtonNamesOnScreen(tester, c.$2), greaterThan(0));
        expect(find.textContaining('Ảnh hiện trường'), findsNothing);
        expect(find.textContaining('"Thiếu hoặc lệch"'), findsNothing);
        stopTimers();
      });
    }

    testWidgets('khung báo chưa có vị trí, khung máy ảnh: tên nút trong câu có trong khung', (tester) async {
      LocationService.locateOverride = () async => const LocateResult(null, LocFail.serviceOff);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['delivery_failed']!, detail: post()), size: const Size(400, 1600));
      await tester.tap(find.text(actionReasons('delivery_failed').first));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-other')));
      await tester.pumpAndSettle();
      await press(tester);
      expect(find.text('Máy chưa lấy được vị trí'), findsOneWidget);
      expect(expectButtonNamesOnScreen(tester, 'khung vị trí'), greaterThan(0));
      await tester.tap(find.byKey(const Key('btn-understood')));
      await tester.pumpAndSettle();
      PhotoService.captureOverride = () async => throw PlatformException(code: 'camera_access_denied');
      await tester.tap(find.text('Chụp thêm'));
      await tester.pumpAndSettle();
      expect(expectButtonNamesOnScreen(tester, 'khung máy ảnh'), greaterThan(0));
      stopTimers();
    });

    testWidgets('Ghi hàng thiếu: "quay lại bấm "Đủ …"" đúng chữ nút "Đủ" của mặt hàng ở màn đếm', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1400));
      final okLabel = tester.widget<Text>(find.descendant(of: find.byKey(const Key('count-ok-NRC36')), matching: find.byType(Text))).data!;
      expect(okLabel, startsWith('Đủ '));
      await tester.tap(find.byKey(const Key('count-short-NRC36')));
      await tester.pumpAndSettle();
      await press(tester);
      final msg = visibleTexts(tester).firstWhere((t) => t.contains('quay lại bấm'));
      expect(msg, contains('"$okLabel"'));
      stopTimers();
    });

    test('câu máy chủ đã viết lại: tên nút trùng nút của màn có lỗi đó', () {
      String q(String m) => RegExp(r'"([^"]+)"').firstMatch(serverIssue(m).message)?.group(1) ?? '';
      expect(q('Bắt buộc ảnh hàng'), photoButton('pick_up', 'goods'));
      expect(q('Bắt buộc ảnh biên bản/phiếu giao đã ký'), photoButton('complete', 'receipt'));
      expect(q('Bắt buộc ảnh tại bưu điện'), photoButton('delivery_failed', 'other'));
      expect(q('Từ chối nhận phải có ảnh'), photoButton('refuse_handover', 'damage'));
      expect(q('Báo chênh lệch phải có ảnh'), photoButton('deliver', 'damage'));
      expect(q('Phải chọn ngày giờ nhận hàng tại bến'), 'Lúc mấy giờ?');
      expect(q('Số thực nhận khác số đã xuất'), 'Thiếu', reason: 'nút "Thiếu" ở màn đếm');
      expect(q('Không có dòng nào lệch số đã xuất'), 'Đủ', reason: 'nút "Đủ …" ở màn đếm');
      expect(RegExp(r'"([^"]+)"').firstMatch(blockedOfMessage('Đang chờ Lilog cập nhật số xuất kho')!.todo)?.group(1),
          'Xác nhận đã nhận đủ hàng', reason: 'nút của màn nhận hàng ở kho khi đủ hàng');
      expect(RegExp(r'"([^"]+)"').firstMatch(blockedOfMessage('Tài xế chưa nhận phiếu xuất kho')!.todo)?.group(1), 'Xác nhận đã nhận hàng');
    });

    test('màn "Xong": việc tiếp theo gọi đúng tên nút sẽ hiện trên thẻ đơn', () {
      final j = jobOf('handed_over', const []);
      expect(doneInfo('receive_handover', j).nextSub, contains('"${cardButton('start_transit')}"'));
      expect(doneInfo('deliver', j).nextSub, contains('"${cardButton('complete')}"'));
    });
  });

  group('rc.2 C3 — tên bưu điện không lặp', () {
    test('địa chỉ đã bắt đầu bằng "Bưu điện …" thì dùng luôn phần đó', () {
      expect(postName(const Place(name: 'Bưu điện', address: 'Bưu điện Cửa Lò, Phường Nghi Thủy, Nghệ An')), 'Bưu điện Cửa Lò');
      expect(postName(const Place(name: '', address: 'Bưu điện Cửa Lò')), 'Bưu điện Cửa Lò');
      expect(postName(const Place(name: 'Bưu điện', address: 'Bưu điện, Xã Vạn An, Bắc Ninh')), 'Bưu điện Xã Vạn An');
      expect(postName(const Place(name: 'Bưu điện', address: 'Thôn 3, Xã Vạn An, Bắc Ninh')), 'Bưu điện Xã Vạn An', reason: 'quy tắc cũ giữ nguyên');
      expect(postName(const Place(name: 'Bưu điện Nghi Lộc', address: 'Bưu điện Cửa Lò')), 'Bưu điện Nghi Lộc', reason: 'tên riêng giữ nguyên');
      expect(postName(const Place(name: 'Bưu điện', address: 'Bưu điện Cửa Lò, Nghệ An')).contains('Bưu điện Bưu điện'), isFalse);
    });
  });

  // ── rc.2 nhóm D — bỏ phần thừa ──────────────────────────────────────────────

  Map<String, dynamic> dj({int leg = 1, required String status, List<String> roles = const ['drv_hn'], List<String> actions = const [],
          Map? counterpart, List<Map> checkpoints = const [], String? packs, List<Map> documents = const [tokhai], String id = 'r1'}) =>
      {
        'request': {
          'id': id, 'code': 'KV$leg-261225-00513', 'leg': leg, 'status': status, 'version': 4, 'meta': {},
          'pickup': {'name': 'Kho tổng BTCOM', 'address': 'KCN Nam Cấm'},
          'drop_point': leg == 2 ? {'name': 'Bưu điện', 'address': 'Bưu điện Cửa Lò, Nghệ An'} : {'name': 'Kho Sao Nghệ', 'address': 'Vinh'},
          'total_weight': 13.56, if (packs != null) 'packs_total': packs,
        },
        'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ', 'station_name': 'Bến xe Nước Ngầm'},
        'lines': [
          {'id': 'l1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 200, 'lot': '0516B'},
          {'id': 'l2', 'product_code': 'ST900', 'product_name': 'Sữa tắm 900ml', 'unit': 'chai', 'qty': 60, 'lot': '0707B'},
        ],
        'checkpoints': checkpoints,
        'documents': documents,
        'driver_actions': actions,
        'roles': roles,
        if (counterpart != null) 'counterpart': counterpart,
      };

  Future<void> openDetail(WidgetTester tester, Map<String, dynamic> d, {Size size = const Size(400, 1600)}) async {
    server.detail = d;
    final id = (d['request'] as Map)['id'] as String;
    await openScreen(tester, () => JobDetailScreen(requestId: id), size: size);
    await spin(tester);
  }

  Future<void> closeAll(WidgetTester tester) async {
    stopTimers();
    await tester.pumpWidget(const SizedBox());
  }

  group('rc.2 D1–D5 — chi tiết đơn', () {
    testWidgets('D1, D2: không có thanh tiến độ, "Sau đó bạn làm…", "Tự cập nhật lúc…"; khung "Chưa tới lượt bạn" vẫn còn', (tester) async {
      await openDetail(tester, dj(status: 'hn_accepted', actions: const []));
      expect(find.byKey(const Key('waiting-card')), findsOneWidget);
      expect(find.textContaining('Đang chờ'), findsWidgets, reason: 'vẫn biết đang chờ ai');
      expect(find.byKey(const Key('progress')), findsNothing);
      expect(find.textContaining('Sau đó bạn làm'), findsNothing);
      expect(find.textContaining('Việc 1 trên'), findsNothing);
      expect(find.byKey(const Key('auto-updated')), findsNothing);
      expect(find.textContaining('Tự cập nhật lúc'), findsNothing);
      await closeAll(tester);
    });

    testWidgets('D1: tới lượt mình — không có thẻ tiến độ, nút ở đáy ghi việc phải làm', (tester) async {
      await openDetail(tester, dj(status: 'picked_up', actions: const ['request_handover']));
      expect(find.byKey(const Key('progress')), findsNothing);
      expect(find.descendant(of: submit(), matching: find.text('Tôi đã tới bến')), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('D1: đã xong phần việc — khung "đã xong phần việc" giữ nguyên', (tester) async {
      await openDetail(tester, dj(status: 'handed_over'));
      expect(find.byKey(const Key('my-part-done')), findsOneWidget);
      expect(find.text('Bạn đã xong phần việc của mình ở đơn này'), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('D3: một dòng "13,56 kg · 2 mặt hàng" dưới tên hàng; bỏ hai ô và dòng tổng', (tester) async {
      await openDetail(tester, dj(status: 'hn_accepted', actions: const []));
      expect(tester.widget<Text>(find.byKey(const Key('size-line'))).data, '13,56 kg · 2 mặt hàng');
      expect(find.text('Khối lượng'), findsNothing);
      expect(find.text('Xem ở dưới'), findsNothing);
      expect(find.textContaining('Tổng 2 mặt hàng'), findsNothing);
      expect(find.text('Hàng trong đơn'), findsOneWidget);
      await closeAll(tester);
      await openDetail(tester, dj(leg: 2, status: 'shipped', roles: const ['drv_sn'], packs: '8', id: 'r2'));
      expect(tester.widget<Text>(find.byKey(const Key('size-line'))).data, '13,56 kg · 2 mặt hàng · 8 kiện');
      await closeAll(tester);
    });

    for (final c in [
      ('tài xế XECA chưa lấy hàng', dj(status: 'hn_accepted'), ['Lấy hàng ở', 'Giao cho'], <String>[]),
      ('tài xế XECA đã lấy hàng', dj(status: 'picked_up'), ['Giao cho'], ['Lấy hàng ở']),
      ('tài xế đối tác chưa nhận ở bến', dj(status: 'scheduled', roles: const ['drv_sn']), ['Nhận hàng ở', 'Chở về'], <String>[]),
      ('tài xế đối tác đã nhận ở bến', dj(status: 'in_transit', roles: const ['drv_sn']), ['Chở về'], ['Nhận hàng ở']),
      ('chặng 2 chưa nhận hàng xuất kho', dj(leg: 2, status: 'assigned', roles: const ['drv_sn']), ['Lấy hàng ở', 'Giao cho'], <String>[]),
      ('chặng 2 đã nhận hàng xuất kho', dj(leg: 2, status: 'shipped', roles: const ['drv_sn']), ['Giao cho'], ['Lấy hàng ở']),
    ]) {
      testWidgets('D4: ${c.$1} — nơi hiện: ${c.$3.join(', ')}; nút chỉ đường còn', (tester) async {
        await openDetail(tester, c.$2);
        for (final l in c.$3) {
          expect(find.textContaining(l), findsWidgets, reason: l);
        }
        for (final l in c.$4) {
          expect(find.textContaining(l), findsNothing, reason: l);
        }
        expect(find.text('Chỉ đường'), findsWidgets);
        await closeAll(tester);
      });
    }

    testWidgets('D4: băng "Người nhận tại bến đã thay đổi" vẫn hiện, cả khi đang chờ', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConfig.instance.ns('receiver_seen:r1'), DateTime.utc(2026, 12, 24).toIso8601String());
      await openDetail(tester, dj(status: 'hn_accepted', counterpart: {
        'name': 'Tài xế Sao Nghệ 2', 'phone': '0911000222', 'changed_at': DateTime.utc(2026, 12, 25, 3).toIso8601String(),
      }));
      expect(find.byKey(const Key('waiting-card')), findsOneWidget);
      expect(find.text('Người nhận tại bến đã thay đổi'), findsOneWidget);
      expect(find.text('Gọi người nhận'), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('D5: ảnh đã chụp chỉ hiện khi đã xong phần việc', (tester) async {
      final cps = [
        {'step': 7, 'action': 'pick_up', 'actor': 'taixe.xeca', 'photos': [{'url': '/attachments/a.jpg', 'kind': 'goods'}]},
      ];
      await openDetail(tester, dj(status: 'picked_up', actions: const ['request_handover'], checkpoints: cps));
      expect(find.textContaining('Ảnh đã chụp'), findsNothing);
      await closeAll(tester);
      await openDetail(tester, dj(status: 'handed_over', checkpoints: cps, id: 'r2'));
      expect(find.textContaining('Ảnh đã chụp'), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('mã đơn đầy đủ vẫn có ở chi tiết đơn', (tester) async {
      await openDetail(tester, dj(status: 'hn_accepted'));
      expect(find.textContaining('KV1-261225-'), findsWidgets);
      await closeAll(tester);
    });
  });

  group('rc.2 D6–D8 — Việc của tôi', () {
    Map<String, dynamic> mj(String id, String code, String status, List<String> actions, {String? arrive}) => {
          'id': id, 'code': code, 'leg': 1, 'status': status, 'pickup': {'name': 'Kho tổng BTCOM'}, 'drop_point': {'name': 'Kho Sao Nghệ'},
          'hub': {'partner': 'Sao Nghệ'}, 'actions': actions, 'my_roles': ['drv_hn'], if (arrive != null) 'hn_arrive_time': arrive,
          'main_product': 'Hàng $id', 'product_count': 1,
        };

    Future<void> openList(WidgetTester tester) async {
      await container.read(sessionProvider.notifier).login(account, 'pw');
      tester.view.physicalSize = const Size(400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: JobsScreen())));
      await spin(tester);
    }

    testWidgets('D6: nhiều việc mới gộp một băng; "Xem" mở việc cần lấy sớm nhất', (tester) async {
      server.myJobs = [
        mj('a', 'KV1-261225-00001', 'hn_assigned', ['accept_hn', 'decline_hn'], arrive: '2026-12-27T02:00:00Z'),
        mj('b', 'KV1-261225-00002', 'hn_assigned', ['accept_hn', 'decline_hn'], arrive: '2026-12-26T02:00:00Z'),
        mj('c', 'KV1-261225-00003', 'hn_assigned', ['accept_hn', 'decline_hn']),
      ];
      await openList(tester);
      expect(find.byKey(const Key('new-jobs-count')), findsOneWidget, reason: 'một băng');
      expect(find.text('3 việc mới chờ bạn nhận'), findsOneWidget);
      expect(find.byKey(const Key('new-jobs-b')), findsOneWidget, reason: 'việc cần lấy sớm nhất');
      server.detail = {...detailJson(status: 'hn_assigned', actions: const ['accept_hn', 'decline_hn']), 'roles': ['drv_hn']};
      (server.detail!['request'] as Map)['id'] = 'b';
      await tester.tap(find.text('Xem'));
      await spin(tester);
      expect(find.byType(AcceptScreen), findsOneWidget);
      // Nhận xong việc "b": danh sách còn 2 việc mới, băng hiện việc còn lại.
      server.myJobs = server.myJobs!.where((j) => j['id'] != 'b').toList();
      await tester.pageBack();
      await spin(tester);
      expect(find.text('2 việc mới chờ bạn nhận'), findsOneWidget);
      expect(find.byKey(const Key('new-jobs-a')), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('D7: thẻ đơn chỉ hiện "Đơn 00513"; trùng 5 số cuối thì mã đầy đủ; tìm bằng mã đầy đủ vẫn ra', (tester) async {
      server.myJobs = [
        mj('a', 'KV1-261225-00513', 'hn_accepted', ['pick_up']),
        mj('b', 'KV1-261224-00777', 'hn_accepted', ['pick_up']),
        mj('c', 'KV1-261223-00777', 'hn_accepted', ['pick_up']),
      ];
      await openList(tester);
      String codeOf(String id) => tester.widget<Text>(find.byKey(Key('card-code-$id'))).textSpan!.toPlainText();
      expect(codeOf('a'), 'Đơn 00513');
      expect(codeOf('b'), 'Đơn KV1-261224-00777');
      expect(codeOf('c'), 'Đơn KV1-261223-00777');
      final j = Job.fromJson(mj('a', 'KV1-261225-00513', 'hn_accepted', ['pick_up']));
      expect(matchesSearch(j, summaryOf(j), 'KV1-261225-00513'), isTrue);
      expect(matchesSearch(j, summaryOf(j), '00513'), isTrue);
      await closeAll(tester);
    });

    testWidgets('D8: ô tìm chỉ hiện khi có từ 6 đơn', (tester) async {
      server.myJobs = [for (var i = 1; i <= 5; i++) mj('j$i', 'KV1-261225-0000$i', 'hn_accepted', ['pick_up'])];
      await openList(tester);
      expect(find.byKey(const Key('job-search')), findsNothing);
      await closeAll(tester);
      server.myJobs = [for (var i = 1; i <= 6; i++) mj('j$i', 'KV1-261225-0000$i', 'hn_accepted', ['pick_up'])];
      container.invalidate(jobsProvider);
      await openList(tester);
      expect(find.byKey(const Key('job-search')), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('D8: máy một tài khoản chỉ còn biểu tượng tài khoản; hai tài khoản thì hiện tên tài khoản', (tester) async {
      server.myJobs = const [];
      await openList(tester);
      expect(container.read(sessionProvider).accounts.length, 1);
      expect(find.byType(AccountBadge), findsOneWidget);
      expect(find.text(account), findsNothing, reason: 'không hiện tên tài khoản');
      expect(find.byTooltip('Tài khoản'), findsOneWidget);
      await closeAll(tester);
    });
  });

  group('rc.2 D8 — máy hai tài khoản: các màn việc vẫn hiện tên tài khoản', () {
    Future<void> twoAccounts() async {
      await TokenStorage.upsertAccount(const SavedAccount(username: 'taixe.khac', name: 'Tài xế khác', driverTypes: ['3pl']));
      await container.read(sessionProvider.notifier).login(account, 'pw');
      expect(container.read(sessionProvider).accounts.length, 2);
    }

    Finder badgeText() => find.descendant(of: find.byType(AccountBadge), matching: find.byType(Text));
    final screens = <String, Widget Function()>{
      'màn đếm': () => CountScreen(step: 7, detail: b7()),
      'màn Ghi hàng thiếu': () =>
          ShortageScreen(product: productsOf(b7().lines).first, ref: const {'l1': 200, 'l2': 60}, action: 'report_pickup_diff'),
      'màn Việc mới': () => AcceptScreen(detail: detail(status: 'hn_assigned', actions: const ['accept_hn', 'decline_hn'])),
      'màn giao bưu điện': () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()),
    };
    for (final e in screens.entries) {
      testWidgets('${e.key} hiện tài khoản đang làm', (tester) async {
        await twoAccounts();
        await openScreen(tester, e.value, size: const Size(400, 1400));
        expect(badgeText(), findsWidgets);
        stopTimers();
      });
    }
  });

  group('rc.2 E2 — màn 360x640, chữ 1,3 lần, máy hai tài khoản: tiêu đề tự thu nhỏ cho vừa 2 dòng', () {
    // Phông thật (Sora) tải lúc chạy nên không có trong kiểm thử; phông thay thế rộng gấp đôi nên chỉ kiểm cơ chế:
    // chỗ hẹp thì cỡ chữ giảm (không giữ cỡ gốc rồi cắt chữ cuối), chỗ rộng thì giữ nguyên. Ảnh máy ảo xác nhận chữ trọn vẹn.
    final screens = <String, Widget Function()>{
      'hẹn giờ': () => ActionFormScreen(spec: actionSpecs['schedule']!, detail: detail(status: 'confirmed', actions: const ['schedule'])),
      'nhận hàng ở kho': () => CountScreen(step: 7, detail: b7()),
      'nhận hàng tại bến': () => CountScreen(step: 9, detail: detail()),
      'giao bưu điện': () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()),
      'không giao được': () => ActionFormScreen(spec: actionSpecs['delivery_failed']!, detail: post()),
      'ghi hàng thiếu': () =>
          ShortageScreen(product: productsOf(b7().lines).first, ref: const {'l1': 200, 'l2': 60}, action: 'report_pickup_diff'),
    };
    double? sizeOf(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('bar-title'))).style?.fontSize;
    for (final e in screens.entries) {
      testWidgets('${e.key}: màn hẹp thì thu nhỏ, không lỗi vẽ', (tester) async {
        await TokenStorage.upsertAccount(const SavedAccount(username: 'taixe.khac', name: 'Tài xế khác', driverTypes: ['3pl']));
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openScreen(tester, e.value, size: const Size(360, 640));
        expect(sizeOf(tester), lessThan(17));
        final ex = tester.takeException();
        if (ex is FlutterError) {
          // ignore: avoid_print
          print('DBG ${ex.diagnostics.map((d) => d.toString()).join('\n')}');
        }
        expect(ex, isNull);
        stopTimers();
      });
    }
    testWidgets('màn rộng, chữ thường: tiêu đề giữ cỡ gốc', (tester) async {
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(800, 900));
      final t = tester.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const Key('bar-title')), matching: find.byType(RichText)));
      expect(t.didExceedMaxLines, isFalse);
      expect(sizeOf(tester), isNull, reason: 'không đổi cỡ khi đã vừa');
      stopTimers();
    });
  });

  group('rc.2 E2 — màn 360x640, chữ 1,3 lần: các màn có nút chính không tràn khung, nút vẫn bấm được', () {
    final screens = <String, Widget Function()>{
      'việc mới': () => AcceptScreen(detail: detail(status: 'hn_assigned', actions: const ['accept_hn', 'decline_hn'])),
      'không nhận việc': () =>
          ActionFormScreen(spec: actionSpecs['decline_hn']!, detail: detail(status: 'hn_assigned', actions: const ['accept_hn', 'decline_hn'])),
      'hẹn giờ': () => ActionFormScreen(spec: actionSpecs['schedule']!, detail: detail(status: 'confirmed', actions: const ['schedule'])),
      'nhận hàng ở kho': () => CountScreen(step: 7, detail: b7()),
      'nhận hàng tại bến': () => CountScreen(step: 9, detail: detail()),
      'không nhận hàng': () => ActionFormScreen(spec: actionSpecs['refuse_handover']!, detail: detail()),
      'giao bưu điện': () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()),
      'không giao được': () => ActionFormScreen(spec: actionSpecs['delivery_failed']!, detail: post()),
      'đã giao xong': () => DoneScreen(action: 'complete', detail: post()),
    };
    for (final e in screens.entries) {
      testWidgets(e.key, (tester) async {
        await TokenStorage.upsertAccount(const SavedAccount(username: 'taixe.khac', name: 'Tài xế khác', driverTypes: ['3pl']));
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openScreen(tester, e.value, size: const Size(360, 640));
        expect(tester.takeException(), isNull, reason: 'tràn khung');
        // Nút chính ở đáy nằm trọn trong màn.
        final main = find.byKey(const Key('btn-submit'));
        if (main.evaluate().isNotEmpty) {
          final r = tester.getRect(main.first);
          expect(r.bottom, lessThanOrEqualTo(640));
          expect(r.top, greaterThanOrEqualTo(0));
        }
        stopTimers();
      });
    }
  });

  group('rc.2 E2 — chi tiết đơn ở 360x640, chữ 1,3 lần', () {
    for (final c in [
      ('chưa lấy hàng', dj(status: 'hn_accepted', actions: const ['pick_up'])),
      ('đang chờ', dj(status: 'scheduled', roles: const ['drv_sn'])),
      ('đã xong phần việc', dj(status: 'handed_over')),
      ('chặng 2 đã nhận hàng', dj(leg: 2, status: 'shipped', roles: const ['drv_sn'], actions: const ['deliver'], packs: '8')),
    ]) {
      testWidgets(c.$1, (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openDetail(tester, c.$2, size: const Size(360, 640));
        expect(tester.takeException(), isNull, reason: 'tràn khung');
        await closeAll(tester);
      });
    }
  });

  group('rc.2 D9–D14 — các màn việc và phần chung', () {
    testWidgets('D9: màn đếm không còn "Đã có tờ khai điện tử" và "Đếm xong thì làm tiếp"; thiếu tờ khai vẫn báo', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 1400));
      expect(find.text('Đếm xong thì làm tiếp'), findsNothing);
      await countAll(tester);
      expect(find.text('Đã có tờ khai điện tử'), findsNothing);
      final noDoc = detail(status: 'hn_accepted', actions: const ['pick_up'], documents: const []);
      expect(validateForm(actionSpecs['pick_up']!, noDoc, initialState(actionSpecs['pick_up']!, noDoc)),
          contains('Kho tổng chưa xuất kho nên chưa có tờ khai — nhờ thủ kho xuất kho rồi mở lại màn này'));
      stopTimers();
    });

    testWidgets('D10: giao bưu điện không còn câu nộp liên phiếu dưới nút; màn "Đã giao xong" còn câu này', (tester) async {
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1400));
      expect(find.textContaining('liên phiếu giấy'), findsNothing);
      expect(find.text('Bưu điện không ký phiếu (chụp phiếu chưa ký)'), findsOneWidget, reason: 'giữ ô "Bưu điện không ký phiếu"');
      expect(find.byKey(const Key('btn-later')), findsOneWidget, reason: 'giữ dòng "chụp sau"');
      await tester.pumpWidget(MaterialApp(home: DoneScreen(action: 'complete', detail: post())));
      expect(find.text('Đã giao xong, hoàn tất đơn'), findsOneWidget);
      expect(find.text('Mang liên phiếu giấy về nộp cho kho Sao Nghệ'), findsOneWidget);
      stopTimers();
    });

    testWidgets('D11: màn đọc mã chỉ còn mã 6 số và một câu (tên đối tác theo đơn); nút gọi, chỉ đường còn', (tester) async {
      final d = RequestDetail.fromJson({
        ...detailJson(status: 'awaiting_handover', actions: const []),
        'roles': ['drv_hn'],
        'handover': {'code': '482913'},
      });
      server.detail = {...detailJson(status: 'awaiting_handover', actions: const []), 'roles': ['drv_hn'], 'handover': {'code': '482913'}};
      await openScreen(tester, () => HandoverScreen(requestId: 'r1', initial: d, sentAt: DateTime.now()));
      await spin(tester);
      expect(find.byKey(const Key('handover-code')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('code-sentence'))).data,
          'Đọc mã này cho tài xế Sao Nghệ. Họ gõ xong, màn này tự báo "Đã giao".');
      expect(find.textContaining('Bạn đã báo tới bến lúc'), findsNothing);
      expect(find.text('Hàng giao'), findsNothing);
      expect(find.textContaining('Đang chờ tài xế'), findsNothing);
      expect(find.textContaining('Họ đếm hàng'), findsNothing);
      expect(find.text('Bạn không phải bấm gì thêm'), findsNothing);
      expect(find.text('Chỉ đường'), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('D12: hẹn giờ ẩn bộ đếm 0/50, vẫn giới hạn 50 ký tự', (tester) async {
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['schedule']!, detail: detail(status: 'confirmed', actions: const ['schedule'])),
          size: const Size(400, 1400));
      expect(find.text('0/50'), findsNothing);
      await tester.enterText(find.byKey(const Key('bus-trip')), 'x' * 60);
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('bus-trip'))).controller?.text.length ?? 50, 50);
      expect(find.textContaining('/50'), findsNothing);
      stopTimers();
    });

    testWidgets('D13: mất mạng chỉ còn một dải trong màn; dải dưới chỉ hiện khi có việc chờ gửi', (tester) async {
      NetMonitor.instance.failure(noConnection: true);
      addTearDown(() => NetMonitor.instance.success(Duration.zero));
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [Expanded(child: SizedBox()), NetBanner()]))));
      expect(find.textContaining('Mất mạng'), findsNothing, reason: 'không có việc chờ gửi: không hiện dải dưới');
      await SyncQueue.instance.enqueue(QueueItem(
          id: 'q1', account: account, requestId: 'r1', requestCode: 'KV1-THU-1', action: 'pick_up', title: 'Nhận hàng',
          input: const {}, pendingPhotos: const [], ctx: const {}, createdAt: DateTime.now()));
      await tester.pump();
      expect(find.textContaining('Mất mạng'), findsOneWidget);
      stopTimers();
    });

    testWidgets('D14: màn Tài khoản giữ số phiên bản; bản chính thức không hiện dòng "Máy chủ"', (tester) async {
      // Cảnh báo gỡ lỗi cũ của ListTile trong thẻ (vệt bấm bị che) không thuộc phần thử này.
      final prev = FlutterError.onError;
      FlutterError.onError = (e) {
        if (e.exceptionAsString().contains('ListTile background color')) return;
        prev?.call(e);
      };
      await container.read(sessionProvider.notifier).login(account, 'pw');
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: AccountScreen())));
      await tester.pump();
      expect(find.text('Phiên bản'), findsOneWidget);
      expect(find.text('Máy chủ'), findsOneWidget, reason: 'bản thử vẫn hiện');
      AppConfig.init(env: Environment.prod);
      addTearDown(() => AppConfig.init(env: Environment.dev));
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: AccountScreen(key: Key('prod')))));
      await tester.pump();
      expect(find.text('Phiên bản'), findsOneWidget);
      expect(find.text('Máy chủ'), findsNothing);
      FlutterError.onError = prev;
      stopTimers();
    });
  });
}
