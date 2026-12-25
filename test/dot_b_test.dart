// Đợt B — giao diện mới cho ứng dụng tài xế (_xem-thu/giao-dien-dot-B). Kiểm thử:
//   - mục 2b: đếm từng mặt hàng, không chọn sẵn, lưu trên máy theo tài khoản / đơn / bước, kho sửa phiếu, mặt hàng nhiều lô;
//   - bấm khi còn thiếu: cuộn tới chỗ thiếu, viền đỏ, dòng "Còn thiếu…" trên nút;
//   - gộp hai thao tác (nhận phiếu + nhận hàng xuất kho; về kho) kể cả thao tác sau bị từ chối;
//   - bảng ánh xạ lỗi máy chủ "Vì sao / Bạn làm gì"; danh sách việc (nhóm, tìm, tên hàng chính).
// Kèm các ca của 1.1.2+10 còn đúng ở đợt B (câu chữ, giữ nhắc việc của đơn khác, nhãn, câu "đang chờ").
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
import 'package:xeca_driver/models/labels.dart';
import 'package:xeca_driver/models/count_state.dart';
import 'package:xeca_driver/models/job_view.dart';
import 'package:xeca_driver/models/server_errors.dart';
import 'package:xeca_driver/screens/jobs/count_screen.dart';
import 'package:xeca_driver/screens/jobs/done_screen.dart';
import 'package:xeca_driver/screens/jobs/job_detail_screen.dart';
import 'package:xeca_driver/screens/jobs/step_screens.dart';
import 'package:xeca_driver/services/count_store.dart';
import 'package:xeca_driver/widgets/flow_kit.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/providers/providers.dart';
import 'package:xeca_driver/providers/session_provider.dart';
import 'package:xeca_driver/screens/jobs/action_form_screen.dart';
import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/services/location_service.dart';
import 'package:xeca_driver/services/offline_store.dart';
import 'package:xeca_driver/services/photo_service.dart';
import 'package:xeca_driver/services/push_service.dart';
import 'package:xeca_driver/services/sync_queue.dart';
import 'package:xeca_driver/services/xeca_api.dart';
import 'package:xeca_driver/widgets/push_listener.dart';
import 'package:xeca_driver/widgets/top_notice.dart';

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
    SyncQueue.instance.resetForTest();
    container.dispose();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// Mở màn nhập từ một màn cha (để màn nhập đóng lại được) trên màn hình nhỏ như điện thoại thấp.
  Future<void> openForm(WidgetTester tester, String action, RequestDetail d) async {
    tester.view.physicalSize = const Size(400, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await container.read(sessionProvider.notifier).login(account, 'pw');
    await OfflineStore.saveDetail(account, 'r1', detailJson(status: d.job.status, actions: d.driverActions));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<bool>(builder: (_) => ActionFormScreen(spec: actionSpecs[action]!, detail: d))),
                child: const Text('mở màn nhập'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('mở màn nhập'));
    await tester.pumpAndSettle();
  }

  /// Cuộn tới nút, bấm, rồi cho giao diện chạy một lúc (không chờ "yên hẳn": vòng xoay đang tải ảnh quay mãi).
  Future<void> tapReal(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(f);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Dừng đồng hồ của dòng báo và hàng chờ trước khi ca kiểm thử kết thúc.
  void stopTimers() {
    TopNotice.hide();
    SyncQueue.instance.resetForTest();
  }

  Finder submit() => find.byKey(const Key('btn-submit'));
  Finder summary() => find.byKey(const Key('form-error-summary'));

  /// Mở một màn bất kỳ từ màn cha (để màn đó đóng / thay được) trên màn hình nhỏ như điện thoại thấp.
  Future<void> openScreen(WidgetTester tester, Widget Function() screen, {Size size = const Size(400, 720)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await container.read(sessionProvider.notifier).login(account, 'pw');
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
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

  Finder statusText(String t) => find.byWidgetPredicate((w) => w is Text && w.key == const Key('form-status') && w.data == t);

  group('Đợt B 2b — đếm từng mặt hàng (lõi)', () {
    final d3 = RequestDetail.fromJson({
      ...detailJson(status: 'hn_accepted', actions: const ['pick_up', 'report_pickup_diff']),
      'lines': [
        {'id': 'a1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 19, 'lot': 'L1', 'weight': 70},
        {'id': 'a2', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 108, 'lot': 'L2', 'weight': 390},
        {'id': 'a3', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 73, 'lot': 'L3', 'weight': 260},
        {'id': 'b1', 'product_code': 'NRC75', 'product_name': 'Nước rửa chén 750g', 'unit': 'chai', 'qty': 180, 'weight': 135},
      ],
    });
    final ref = referenceQty(actionSpecs['pick_up']!, d3);

    test('gộp các lô cùng mã hàng thành một mặt hàng; chưa bấm thì chưa đếm (không chọn sẵn)', () {
      final ps = productCounts(d3.lines, ref, const CountDraft());
      expect(ps.map((p) => p.product.name), ['Nước rửa chén 3,6kg', 'Nước rửa chén 750g']);
      expect(ps.first.expected, 200);
      expect(ps.every((p) => p.status == CountStatus.todo), isTrue);
    });

    test('mặt hàng 3 lô: "Đủ" là đủ cả 3 lô; thiếu ở một lô thì chỉ dòng lô đó mang lý do', () {
      final p = productsOf(d3.lines).first;
      var draft = markAll(const CountDraft(), p, ref);
      expect(productCounts(d3.lines, ref, draft).first.status, CountStatus.ok);
      draft = markShort(draft, p, ref, {'a2': 106}, const ShortInfo(chip: 'Hàng vỡ, móp', photos: [Photo('/u/1.jpg', 'damage')]));
      draft = markAll(draft, productsOf(d3.lines)[1], ref);
      final pc = productCounts(d3.lines, ref, draft);
      expect(pc.first.status, CountStatus.short);
      expect(pc.first.counted, 198);
      expect(shortSummary(pc), 'Nhận thiếu 2 can ở 1 mặt hàng');
      expect(countLines(d3.lines, ref, draft), [
        {'request_line': 'a1', 'qty': 19},
        {'request_line': 'a2', 'qty': 106, 'reason': 'Hàng vỡ, móp'},
        {'request_line': 'a3', 'qty': 73},
        {'request_line': 'b1', 'qty': 180},
      ], reason: 'gửi một lần, đủ mọi dòng và mọi lô');
      expect(productCounts(d3.lines, ref, unmark(draft, p)).first.status, CountStatus.todo, reason: '"Đếm lại"');
    });

    test('kho sửa phiếu: số mới bằng số đã đếm thì giữ; khác thì về "chưa đếm" và nói rõ số mới; lô mới là chưa đếm', () {
      final p = productsOf(d3.lines).first;
      var draft = markShort(const CountDraft(), p, ref, {'a2': 106}, const ShortInfo(chip: 'Giao thiếu'));
      draft = markAll(draft, productsOf(d3.lines)[1], ref);
      // Kho sửa lô 2 còn 106 (đúng số đã đếm) → cả mặt hàng thành đủ.
      final fixed = {...ref, 'a2': 106};
      var r = reconcile(draft, fixed);
      expect(productCounts(d3.lines, fixed, r.draft).first.status, CountStatus.ok);
      expect(r.changed, isEmpty);
      // Kho sửa lô 2 còn 107 (khác số đã đếm) → về "chưa đếm", câu nói rõ số mới.
      final other = {...ref, 'a2': 107};
      r = reconcile(draft, other, unitOf: (_) => 'can');
      final pc = productCounts(d3.lines, other, r.draft, changed: r.changed);
      expect(pc.first.status, CountStatus.todo);
      expect(pc.first.changedNote, 'Kho đã sửa phiếu còn 107 can (bạn đếm được 106 can) — đếm lại');
      expect(pc[1].status, CountStatus.ok, reason: 'mặt hàng không đổi giữ "Đã đếm"');
      // Lô mới xuất hiện.
      r = reconcile(draft, {...ref, 'a4': 5});
      expect(r.draft.lines.containsKey('a4'), isFalse);
    });

    test('lưu trên máy theo tài khoản, đơn, bước — hai tài khoản trên một máy không lẫn nhau; ảnh chỗ thiếu giữ được', () async {
      final p = productsOf(d3.lines).first;
      final draft = markShort(const CountDraft(), p, ref, {'a2': 106},
          const ShortInfo(chip: 'Hàng vỡ, móp', note: 'móp 2 can', photos: [Photo('', 'damage', localPath: '/may/anh.jpg')]));
      await CountStore.save('taixe.a', 'r1', 7, draft);
      expect(await CountStore.load('taixe.b', 'r1', 7), isNull);
      expect(await CountStore.load('taixe.a', 'r1', 9), isNull);
      final back = (await CountStore.load('taixe.a', 'r1', 7))!;
      expect(back.lines['a2']!.counted, 106);
      expect(back.shorts[productKey(p)]!.note, 'móp 2 can');
      expect(back.shorts[productKey(p)]!.photos.single.localPath, '/may/anh.jpg');
      // Đơn đã qua bước đếm → xoá bản đếm.
      await CountStore.prune('taixe.a', {'r1': 'picked_up'});
      expect(await CountStore.load('taixe.a', 'r1', 7), isNull);
    });
  });

  group('Đợt B 2b — màn nhận hàng ở kho / tại bến', () {
    testWidgets('chưa đếm hết thì chưa có nút xác nhận, chỉ "Còn N mặt hàng chưa đếm"; đếm xong mới hiện phần ảnh', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()));
      expect(find.byKey(const Key('count-progress')), findsOneWidget);
      expect(find.text('Đã đếm 0 trên 2 mặt hàng'), findsOneWidget);
      expect(submit(), findsNothing);
      expect(find.byKey(const Key('photo-goods')), findsNothing);
      expect(statusText('Còn 2 mặt hàng chưa đếm'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-NRC36')));
      await tester.pumpAndSettle();
      expect(find.text('Đã đếm 1 trên 2 mặt hàng'), findsOneWidget);
      expect(find.byKey(const Key('counted-NRC36')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('count-ok-ST900')));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-ST900')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo-goods')), findsOneWidget);
      expect(find.text('Đã có tờ khai điện tử'), findsOneWidget);
      expect(find.descendant(of: submit(), matching: find.text('Xác nhận đã nhận đủ hàng')), findsOneWidget);
      expect(statusText('Còn 1 việc: chụp ảnh hàng'), findsOneWidget, reason: 'câu trung tính trước khi bấm');
      stopTimers();
    });

    testWidgets('bấm khi còn thiếu ảnh: cuộn tới ô ảnh, viền đỏ, câu hành động, dòng "Còn thiếu…" trên nút; chụp xong gửi pick_up', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 560));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-NRC36')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('count-ok-ST900')));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-ST900')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();

      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(server.acts, isEmpty);
      expect(find.descendant(of: summary(), matching: find.text('Còn thiếu 1 việc: chụp ảnh hàng.')), findsOneWidget);
      expect(find.text('Chưa có ảnh hàng. Bấm nút trên để chụp.').hitTestable(), findsOneWidget, reason: 'đã cuộn tới chỗ thiếu');

      await tapReal(tester, find.byKey(const Key('photo-goods')));
      await tester.pumpAndSettle();
      expect(summary(), findsNothing, reason: 'sửa xong thì dòng đỏ mất');
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts, hasLength(1));
      expect(server.acts.single[1], 'pick_up');
      expect((server.acts.single[2] as Map)['lines'], [{'request_line': 'l1', 'qty': 200}, {'request_line': 'l2', 'qty': 60}]);
      expect(((server.acts.single[2] as Map)['photos'] as List).single['kind'], 'goods');
      expect(find.byKey(const Key('done-title')), findsOneWidget, reason: 'màn "Xong"');
      expect(await CountStore.load(account, 'r1', 7), isNull, reason: 'xoá bản đếm khi thao tác thành công');
      stopTimers();
    });

    testWidgets('đếm dở rồi thoát, vào lại vẫn đếm tiếp từ chỗ cũ', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-NRC36')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('mở màn'));
      await tester.pumpAndSettle();
      expect(find.text('Đã đếm 1 trên 2 mặt hàng'), findsOneWidget);
      expect(find.byKey(const Key('counted-NRC36')), findsOneWidget);
      stopTimers();
    });

    testWidgets('thiếu: màn "Ghi hàng thiếu" bắt số, lý do bằng nút và ảnh; lưu xong gửi báo thiếu một lần cho cả đơn', (tester) async {
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 800));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-short-NRC36')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Ghi hàng thiếu'), findsOneWidget);
      expect(find.text('Lô nào thiếu?'), findsNothing, reason: 'chỉ một lô thì bỏ câu này');
      expect(find.byKey(const Key('reason-Giao thiếu')), findsOneWidget);
      expect(tester.widget<ChoicePill>(find.byKey(const Key('reason-Giao thiếu'))).selected, isFalse, reason: 'không chọn sẵn lý do');

      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.descendant(of: summary(), matching: find.text('Còn thiếu 3 việc: sửa số đếm được; chọn lý do; chụp ảnh chỗ thiếu.')),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('qty-minus-l1')));
      await tester.tap(find.byKey(const Key('qty-minus-l1')));
      await tester.pumpAndSettle();
      expect(find.text('Thiếu 2 can · cả mặt hàng còn 198 can'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reason-Hàng vỡ, móp')));
      await tapReal(tester, find.byKey(const Key('photo-damage')));
      await tester.pumpAndSettle();
      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('counted-NRC36')), findsOneWidget);
      expect(find.text('198 trên 200 can'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('count-ok-ST900')));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-ST900')));
      await tester.pumpAndSettle();
      expect(find.text('Chưa nhận hàng được ngay'), findsOneWidget);
      expect(find.byKey(const Key('photo-goods')), findsNothing);
      expect(find.descendant(of: submit(), matching: find.text('Gửi báo thiếu hàng cho kho')), findsOneWidget);
      expect(statusText('Nhận thiếu 2 can ở 1 mặt hàng'), findsOneWidget);

      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts.single[1], 'report_pickup_diff', reason: 'không gửi pick_up khi có thiếu');
      expect((server.acts.single[2] as Map)['lines'], [
        {'request_line': 'l1', 'qty': 198, 'reason': 'Hàng vỡ, móp'},
        {'request_line': 'l2', 'qty': 60},
      ]);
      expect(await CountStore.load(account, 'r1', 7), isNotNull, reason: 'giữ phần đã đếm tới khi kho sửa phiếu');
      stopTimers();
    });

    testWidgets('tại bến: có thiếu vẫn nhận hàng; bắt ảnh hàng và mã 6 số; gửi receive_handover kèm lý do', (tester) async {
      await openScreen(tester, () => CountScreen(step: 9, detail: detail(actions: const ['receive_handover', 'refuse_handover'])),
          size: const Size(400, 900));
      expect(find.byKey(const Key('bottom-link')), findsOneWidget, reason: '"Hàng hỏng nặng, không nhận" khi máy chủ trả nút');
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-NRC36')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-ST900')));
      await tester.pumpAndSettle();
      expect(find.byType(CodeInput), findsOneWidget);
      await tester.ensureVisible(submit());
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.descendant(of: summary(), matching: find.text('Còn thiếu 2 việc: chụp ảnh hàng; gõ đủ mã 6 số.')), findsOneWidget);
      expect(server.acts, isEmpty);
      stopTimers();
    });
  });

  group('Đợt B (B7) — bước 18 và 19 trên một màn: "đã giao" rồi "hoàn tất"', () {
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
    http.Response refuse(String detail) => http.Response(
        jsonEncode({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': 'VALIDATION', 'details': [detail]}, 'meta': {}}), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});

    Future<void> fillDelivery(WidgetTester tester) async {
      position = (lat: 18.97, lng: 105.6);
      await openScreen(tester, () => ActionFormScreen(spec: actionSpecs['deliver']!, detail: post()), size: const Size(400, 1400));
      await tester.tap(find.byKey(const Key('btn-all-ok')));
      await tester.enterText(find.byKey(const Key('receiver-name')), 'chị Lan');
      await tester.pumpAndSettle();
    }

    testWidgets('một nút "Đã giao xong, hoàn tất đơn": thiếu ảnh phiếu / ảnh hàng thì báo; đủ thì gửi deliver rồi complete', (tester) async {
      await fillDelivery(tester);
      expect(find.descendant(of: submit(), matching: find.text('Đã giao xong, hoàn tất đơn')), findsOneWidget);
      expect(find.text('Bưu điện không ký phiếu (chụp phiếu chưa ký)'), findsOneWidget);
      expect(find.byKey(const Key('btn-later')), findsOneWidget);
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(server.acts, isEmpty);
      expect(find.descendant(of: summary(), matching: find.text('Còn thiếu 2 việc: chụp phiếu đã ký; chụp hàng tại bưu điện.')), findsOneWidget);

      await tapReal(tester, find.byKey(const Key('photo-receipt')));
      await tapReal(tester, find.byKey(const Key('photo-goods')));
      await tester.pumpAndSettle();
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['deliver', 'complete'], reason: '"hoàn tất" chỉ gửi sau khi "đã giao" được ghi nhận');
      final deliver = server.acts[0][2] as Map, complete = server.acts[1][2] as Map;
      expect(deliver['confirm_by'], 'chị Lan');
      expect((deliver['photos'] as List).map((p) => p['kind']), ['goods'], reason: 'ảnh phiếu thuộc bước 19');
      expect((complete['photos'] as List).map((p) => p['kind']).toSet(), {'receipt', 'goods'});
      expect((server.acts[1][3] as Map).containsKey('expected_version'), isFalse);
      expect(find.text('Đã giao xong, hoàn tất đơn'), findsOneWidget, reason: 'màn "Xong" của bước 19');
      stopTimers();
    });

    testWidgets('"Chưa chụp được phiếu? Lưu phần đã giao, chụp sau": chỉ gửi deliver, không bắt ảnh phiếu', (tester) async {
      await fillDelivery(tester);
      await tapReal(tester, find.byKey(const Key('btn-later')));
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['deliver']);
      expect(find.text('Đã lưu phần đã giao'), findsOneWidget);
      stopTimers();
    });

    testWidgets('"Bưu điện không ký phiếu" giữ nghĩa cũ: deliver kèm no_signature, vẫn chụp phiếu (chưa ký) và hoàn tất', (tester) async {
      await fillDelivery(tester);
      await tester.tap(find.byKey(const Key('no-signature')));
      await tapReal(tester, find.byKey(const Key('photo-receipt')));
      await tapReal(tester, find.byKey(const Key('photo-goods')));
      await tester.pumpAndSettle();
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['deliver', 'complete']);
      expect((server.acts[0][2] as Map)['no_signature'], isTrue);
      stopTimers();
    });

    testWidgets('"đã giao" được, "hoàn tất" bị từ chối → về "chụp sau", không bắt nhập lại', (tester) async {
      server.onAct = (args) => args[1] == 'complete' ? refuse('Bắt buộc ảnh biên bản/phiếu giao đã ký') : ok({'status': 'ok'});
      await fillDelivery(tester);
      await tapReal(tester, find.byKey(const Key('photo-receipt')));
      await tapReal(tester, find.byKey(const Key('photo-goods')));
      await tester.pumpAndSettle();
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['deliver', 'complete']);
      expect(find.text('Đã lưu phần đã giao'), findsOneWidget, reason: 'màn "Xong" của bước 18: nút "Chụp phiếu, hoàn tất" ở "Cần làm ngay"');
      expect(SyncQueue.instance.items, isEmpty, reason: 'không giữ lại thao tác bị từ chối để gửi lại');
      stopTimers();
    });

    testWidgets('ảnh còn đang tải khi bấm: cả hai vào hàng đợi, "hoàn tất" chờ "đã giao" (cùng thứ tự, ảnh chép riêng)', (tester) async {
      api = FakeApi(hold: Completer<void>());
      await fillDelivery(tester);
      await tapReal(tester, find.byKey(const Key('photo-receipt')));
      await tapReal(tester, find.byKey(const Key('photo-goods')));
      await tapReal(tester, submit());
      final items = SyncQueue.instance.items;
      expect(items.map((i) => i.action), ['deliver', 'complete']);
      expect(items[1].dependsOn, items[0].id);
      expect(items[0].pendingPhotos.map((p) => p['kind']), ['goods']);
      expect(items[1].pendingPhotos.map((p) => p['kind']).toSet(), {'receipt', 'goods'});
      final goods0 = items[0].pendingPhotos.single['path'];
      expect(items[1].pendingPhotos.where((p) => p['kind'] == 'goods').single['path'], isNot(goods0));
      stopTimers();
    });

    test('bưu điện nhận 0 (trả về kho): chỉ gửi deliver, không có bước "hoàn tất"', () {
      final d = post();
      final spec = actionSpecs['deliver']!;
      final s = initialState(spec, d)..lines['p1']!.qty = 0;
      expect(deliveredTotal(spec, d, s), 0);
      expect(deliverWithComplete(spec, d, s), isFalse);
      s.lines['p1']!.qty = 58;
      expect(deliverWithComplete(spec, d, s), isTrue);
      expect(deliverWithComplete(actionSpecs['delivery_failed']!, d, s), isFalse);
    });
  });

  group('Sửa lỗi A2 — chỉ xoá bản đếm khi máy chủ đã ghi nhận', () {
    http.Response refuse(String code) => http.Response(jsonEncode({'data': null, 'error': {'code': code, 'message': 'x'}, 'meta': {}}),
        200, headers: {'content-type': 'application/json; charset=utf-8'});

    /// Bản đếm đủ cả hai mặt hàng của b7() với một ảnh hàng chụp trên máy.
    Future<(CountDraft, String)> savedDraft() async {
      final photo = File('${tmp.path}/anh-hang.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
      final d = b7();
      final ref = referenceQty(actionSpecs['pick_up']!, d);
      var draft = const CountDraft();
      for (final p in productsOf(d.lines)) {
        draft = markAll(draft, p, ref);
      }
      draft = draft.copyWith(goodsPhotos: [Photo('', 'goods', localPath: photo.path)]);
      await CountStore.save(account, 'r1', 7, draft);
      return (draft, photo.path);
    }

    QueueItem pickUp(String photoCopy) => QueueItem(
        id: 'op-a2', account: account, requestId: 'r1', requestCode: 'KV1-THU-1', action: 'pick_up', title: 'Nhận hàng',
        input: {'lines': [{'request_line': 'l1', 'qty': 200}, {'request_line': 'l2', 'qty': 60}]},
        pendingPhotos: [{'path': photoCopy, 'kind': 'goods'}], ctx: {'op_id': 'op-a2'}, createdAt: DateTime(2026, 12, 25, 8));

    test('mất mạng: vào hàng đợi thì giữ bản đếm và ảnh; dọn bản đếm không xoá; máy chủ ghi nhận mới xoá', () async {
      await container.read(sessionProvider.notifier).login(account, 'pw');
      final (_, photo) = await savedDraft();
      final copy = await SyncQueue.keepPhoto(File(photo));
      await SyncQueue.instance.enqueue(pickUp(copy));
      await SyncQueue.instance.kick();
      expect(SyncQueue.instance.pendingFor(account), hasLength(1), reason: 'mất mạng: còn trong hàng đợi');
      expect(server.acts, isEmpty);
      expect(await CountStore.load(account, 'r1', 7), isNotNull, reason: 'chưa ghi nhận thì không xoá bản đếm');
      // Danh sách việc (đã áp trước trạng thái "đã nhận hàng") dọn bản đếm: đơn còn trong hàng đợi → giữ.
      await CountStore.prune(account, {'r1': 'picked_up'});
      expect(await CountStore.load(account, 'r1', 7), isNotNull);
      expect(File(photo).existsSync() && File(copy).existsSync(), isTrue, reason: 'không xoá ảnh hàng đợi còn cần');

      server.uploadOk = true;
      await SyncQueue.instance.kick();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(server.acts.single[1], 'pick_up');
      expect(await CountStore.load(account, 'r1', 7), isNull, reason: 'máy chủ đã ghi nhận → xoá bản đếm');
      expect(File(photo).existsSync() || File(copy).existsSync(), isFalse, reason: 'xoá cả ảnh của bản đếm và bản chép');
      stopTimers();
    });

    test('ảnh đang tải rồi bị từ chối: bản đếm còn nguyên số, lý do, ảnh; dọn bản đếm không xoá', () async {
      await container.read(sessionProvider.notifier).login(account, 'pw');
      final d = b7();
      final ref = referenceQty(actionSpecs['pick_up']!, d);
      final damage = File('${tmp.path}/anh-thieu.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
      final p = productsOf(d.lines).first;
      final draft = markShort(const CountDraft(), p, ref, {'l1': 198},
          ShortInfo(chip: 'Hàng vỡ, móp', note: 'móp 2 can', photos: [Photo('', 'damage', localPath: damage.path)]));
      await CountStore.save(account, 'r1', 9, draft);
      server.uploadOk = true;
      server.onAct = (_) => refuse('INVALID_TRANSITION');
      final copy = await SyncQueue.keepPhoto(damage);
      await SyncQueue.instance.enqueue(QueueItem(
          id: 'op-a2r', account: account, requestId: 'r1', requestCode: 'KV1-THU-1', action: 'receive_handover', title: 'Nhận hàng',
          input: {'lines': countLines(d.lines, ref, draft), 'handover_code': '123456'},
          pendingPhotos: [{'path': copy, 'kind': 'damage'}], ctx: {'op_id': 'op-a2r'}, createdAt: DateTime(2026, 12, 25, 8)));
      await SyncQueue.instance.kick();
      expect(server.uploads, 1, reason: 'ảnh đã tải lên');
      expect(SyncQueue.instance.rejectedFor(account).single.action, 'receive_handover');

      await CountStore.prune(account, {'r1': 'handed_over'});
      final back = (await CountStore.load(account, 'r1', 9))!;
      expect(back.lines['l1']!.counted, 198);
      expect(back.shorts[productKey(p)]!.chip, 'Hàng vỡ, móp');
      expect(back.shorts[productKey(p)]!.note, 'móp 2 can');
      expect(back.shorts[productKey(p)]!.photos.single.localPath, damage.path);
      expect(damage.existsSync(), isTrue, reason: 'ảnh của bản đếm còn để gửi lại');
      stopTimers();
    });

    test('dọn bản đếm không bao giờ xoá tệp ảnh mà hàng đợi còn cần', () async {
      await container.read(sessionProvider.notifier).login(account, 'pw');
      final shared = File('${tmp.path}/chung.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
      await CountStore.save(account, 'r9', 7, CountDraft(goodsPhotos: [Photo('', 'goods', localPath: shared.path)]));
      await SyncQueue.instance.enqueue(QueueItem(
          id: 'op-x', account: account, requestId: 'r8', requestCode: 'KV1-THU-8', action: 'pick_up', title: 'x', input: {},
          pendingPhotos: [{'path': shared.path, 'kind': 'goods'}], ctx: {'op_id': 'op-x'}, createdAt: DateTime(2026, 12, 25, 8)));
      await CountStore.prune(account, {'r9': 'picked_up'});
      expect(await CountStore.load(account, 'r9', 7), isNull, reason: 'đơn r9 đã qua bước đếm');
      expect(shared.existsSync(), isTrue, reason: 'tệp hàng đợi của đơn r8 còn cần');
      await SyncQueue.instance.kick(); // chờ lượt gửi nền (mất mạng) xong trước khi dọn thư mục tạm
      stopTimers();
    });

    testWidgets('màn đếm: ảnh còn đang tải khi bấm (vào hàng đợi) → màn "Xong" nhưng bản đếm còn nguyên', (tester) async {
      api = FakeApi(hold: Completer<void>());
      await openScreen(tester, () => CountScreen(step: 7, detail: b7()), size: const Size(400, 900));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-NRC36')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('count-ok-ST900')));
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-ST900')));
      await tester.pumpAndSettle();
      await tapReal(tester, find.byKey(const Key('photo-goods')));
      await tapReal(tester, submit());
      expect(find.byKey(const Key('done-title')), findsOneWidget);
      expect(SyncQueue.instance.items.single.action, 'pick_up');
      final kept = await CountStore.load(account, 'r1', 7);
      expect(kept, isNotNull, reason: 'chưa ghi nhận thì giữ bản đếm');
      expect(kept!.lines.values.every((l) => l.counted == l.expected), isTrue);
      final local = kept.goodsPhotos.single.localPath!;
      final queued = '${SyncQueue.instance.items.single.pendingPhotos.single['path']}';
      expect(queued, isNot(local), reason: 'hàng đợi gửi bản chép riêng, không xoá ảnh của bản đếm');
      expect(File(local).existsSync(), isTrue);
      stopTimers();
    });
  });

  group('Sửa lỗi A1 — kho tổng chưa báo xuất / đang chờ kho sửa phiếu thì chưa cho đếm', () {
    Map<String, dynamic> hn({required int shipped, bool shortage = false, int reportNo = 1, bool split = false}) => {
          ...detailJson(status: 'hn_accepted', actions: const ['pick_up', 'report_pickup_diff']),
          'request': {
            'id': 'r1', 'code': 'KV1-THU-1', 'leg': 1, 'status': 'hn_accepted', 'version': 4, 'shipped_report_no': shipped,
            'meta': shortage ? {'shortage': {'report_no': reportNo}} : {},
          },
          if (split)
            'lines': [
              {'id': 'l1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 19, 'lot': 'L1'},
              {'id': 'l1b', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 108, 'lot': 'L2'},
              {'id': 'l1c', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 73, 'lot': 'L3'},
              {'id': 'l2', 'product_code': 'ST900', 'product_name': 'Sữa tắm 900ml', 'unit': 'chai', 'qty': 60, 'lot': '0707B'},
            ],
        };

    test('chưa báo xuất, hoặc đang chờ kho sửa phiếu: không có "Nhận hàng ở kho"; máy chủ cũ thì dùng chi tiết đã lưu', () {
      Job j(Map<String, dynamic> m) => RequestDetail.fromJson(m).job;
      expect(waitingStock(j(hn(shipped: 0))), isTrue);
      expect(primaryAction(j(hn(shipped: 0))), isNull);
      expect(waitingStock(j(hn(shipped: 1, shortage: true))), isTrue, reason: 'báo thiếu chưa được kho sửa phiếu');
      expect(waitingChip(j(hn(shipped: 1, shortage: true))), 'Chờ kho sửa phiếu');
      expect(primaryAction(j(hn(shipped: 1))), 'pick_up');
      // my_jobs của máy chủ cũ không có shipped_report_no / shortage_pending → lấy theo chi tiết đã lưu.
      final old = Job.fromJson({'id': 'r1', 'code': 'KV1-THU-1', 'leg': 1, 'status': 'hn_accepted', 'actions': ['pick_up']});
      expect(waitingStock(old), isFalse, reason: 'không có gì để biết → như 1.1.x');
      expect(waitingStock(old, cached: j(hn(shipped: 0))), isTrue);
      expect(primaryAction(old, cached: j(hn(shipped: 0))), isNull);
    });

    testWidgets('mở đơn trước khi kho xuất → màn chờ; kho xuất tách 3 lô → tự chuyển, đếm theo mặt hàng gộp lô', (tester) async {
      server.detail = hn(shipped: 0);
      await openScreen(tester, () => const JobDetailScreen(requestId: 'r1'), size: const Size(400, 900));
      expect(find.byKey(const Key('waiting-card')), findsOneWidget);
      expect(find.text('Nhận hàng ở kho'), findsNothing, reason: 'chưa báo xuất thì không mở màn đếm');

      server.detail = hn(shipped: 1, split: true);
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('waiting-card')), findsNothing, reason: 'tự chuyển khi kho xuất xong');
      await tester.tap(find.text('Nhận hàng ở kho'));
      await tester.pumpAndSettle();
      expect(find.byType(CountScreen), findsOneWidget);
      expect(find.text('Đã đếm 0 trên 2 mặt hàng'), findsOneWidget, reason: '3 lô cùng mã hàng là một mặt hàng');
      expect(find.byKey(const Key('count-ok-NRC36')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600)); // nút "Đủ" bỏ qua lần chạm trong 0,5 giây (1.3.0+22)
      await tester.tap(find.byKey(const Key('count-ok-NRC36')));
      await tester.pumpAndSettle();
      final draft = (await CountStore.load(account, 'r1', 7))!;
      expect([for (final id in ['l1', 'l1b', 'l1c']) draft.lines[id]!.counted], [19, 108, 73], reason: '"Đủ" là đủ cả 3 lô');
      stopTimers();
    });

    testWidgets('báo thiếu xong, kho chưa sửa phiếu: không mở lại màn đếm; kho sửa xong thì mở được', (tester) async {
      server.detail = hn(shipped: 1, shortage: true);
      await openScreen(tester, () => const JobDetailScreen(requestId: 'r1'), size: const Size(400, 900));
      expect(find.byKey(const Key('waiting-card')), findsOneWidget);
      expect(find.text('Nhận hàng ở kho'), findsNothing);
      server.detail = hn(shipped: 2, shortage: true); // kho báo xuất lần 2 (đã sửa phiếu) → hết chờ
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.text('Nhận hàng ở kho'), findsOneWidget);
      stopTimers();
    });
  });

  group('Tài xế XECA đã báo tới bến, chờ đối tác gõ mã', () {
    testWidgets('chi tiết đơn không hiện "Chưa tới lượt bạn"; nút "Xem mã giao hàng" mở lại màn mã 6 số', (tester) async {
      server.detail = {
        ...detailJson(status: 'awaiting_handover', actions: const []),
        'roles': ['drv_hn'],
        'handover': {'code': '282010'},
      };
      await openScreen(tester, () => const JobDetailScreen(requestId: 'r1'), size: const Size(400, 900));
      expect(find.byKey(const Key('waiting-card')), findsNothing);
      expect(find.byKey(const Key('at-station')), findsOneWidget);
      await tester.tap(find.text('Xem mã giao hàng'));
      await tester.pumpAndSettle();
      expect(find.byType(HandoverScreen), findsOneWidget);
      for (final c in '282010'.split('')) {
        expect(find.text(c), findsWidgets);
      }
      stopTimers();
    });

    testWidgets('lối rẽ qua màn nhập (về kho bị đòi lý do vị trí): gửi lại được thì còn màn "Xong", không quay về màn cũ', (tester) async {
      server.detail = {...detailJson(status: 'in_transit', actions: const ['request_stock_in']), 'roles': ['drv_sn']};
      server.onAct = (args) => (args.length > 2 && args[2] is Map && (args[2] as Map)['reason'] != null)
          ? ok({'status': 'ok'})
          : http.Response(
              jsonEncode({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': 'VALIDATION',
                'details': ['Vị trí cách Kho Nghi Lộc 244900 m (> 500 m): phải ghi lý do']}, 'meta': {}}),
              200, headers: {'content-type': 'application/json; charset=utf-8'});
      final d = RequestDetail.fromJson(server.detail!);
      await openScreen(tester, () => TransitScreen(detail: d), size: const Size(400, 900));
      await tester.tap(find.text('Đã về tới kho, báo kho nhập hàng'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionFormScreen), findsOneWidget, reason: 'máy chủ đòi lý do → mở phần lý do');
      await tester.tap(find.text('Đã tới kho, máy báo sai vị trí'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi lại'));
      await tester.pumpAndSettle();
      expect(find.byType(DoneScreen), findsOneWidget, reason: 'màn "Xong" không bị đóng');
      expect(find.byType(TransitScreen, skipOffstage: false), findsNothing, reason: 'màn cũ đã rút khỏi ngăn');
      stopTimers();
    });
  });

  group('Về kho khi máy chủ chưa tự ghi bước 10 (máy chủ cũ, hoặc thiết lập tắt)', () {
    testWidgets('bước 10 gửi được, bước 11 bị đòi lý do vị trí: gửi lại theo phiên bản mới, không báo "đơn vừa thay đổi"', (tester) async {
      Map<String, dynamic> at(String status, int version, List<String> actions) {
        final m = detailJson(status: status, actions: actions);
        return {...m, 'request': {...(m['request'] as Map), 'version': version}, 'roles': ['drv_sn']};
      }

      server.detail = at('handed_over', 4, const ['start_transit', 'request_stock_in']);
      http.Response fail(String code, [List<String> details = const []]) => http.Response(
          jsonEncode({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': code, 'details': details}, 'meta': {}}), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
      server.onAct = (args) {
        final input = args[2] as Map;
        final ctx = args.length > 3 && args[3] is Map ? args[3] as Map : const {};
        final cur = ((server.detail!['request'] as Map)['version'] as num).toInt();
        final expected = ctx['expected_version'];
        if (expected != null && expected != cur) return fail('VERSION_CONFLICT');
        if (args[1] == 'start_transit') {
          server.detail = at('in_transit', cur + 1, const ['request_stock_in']);
          return ok({'status': 'in_transit'});
        }
        if (input['reason'] == null) return fail('VALIDATION', ['Vị trí cách Kho Nghi Lộc 244900 m (> 500 m): phải ghi lý do']);
        server.detail = at('awaiting_stock_in', cur + 1, const []);
        return ok({'status': 'awaiting_stock_in'});
      };
      final d = RequestDetail.fromJson(server.detail!);
      await openScreen(tester, () => TransitScreen(detail: d), size: const Size(400, 900));
      await tester.tap(find.text('Đã về tới kho, báo kho nhập hàng'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionFormScreen), findsOneWidget);
      await tester.tap(find.text('Đã tới kho, máy báo sai vị trí'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi lại'));
      await tester.pumpAndSettle();
      expect(find.text('Tôi hiểu rồi'), findsNothing, reason: 'không bị "đơn vừa thay đổi"');
      expect(find.byType(DoneScreen), findsOneWidget);
      expect(server.acts.map((a) => a[1]).toList(), ['start_transit', 'request_stock_in', 'request_stock_in']);
      stopTimers();
    });
  });

  group('Đợt B — gộp hai thao tác (nhận phiếu + nhận hàng xuất kho; về kho)', () {
    RequestDetail shipOut({String px = 'printed'}) => RequestDetail.fromJson({
          'request': {'id': 'r2', 'code': 'KV2-THU-2', 'leg': 2, 'status': 'assigned', 'version': 3, 'meta': {}},
          'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
          'lines': [{'id': 'p1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 40, 'lot': '0516B'}],
          'documents': [{'kind': 'px', 'no': 'PX-77', 'status': px, 'step': 17}],
          'driver_actions': px == 'printed' ? ['receive_px'] : ['ship'],
        });

    testWidgets('gửi receive_px rồi ship; ship bị từ chối thì hiện "Vì sao / Bạn làm gì", lần sau chỉ còn so hàng', (tester) async {
      server.onAct = (args) => args[1] == 'ship'
          ? http.Response(jsonEncode({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': 'VALIDATION',
              'details': ['Chặng 2 phải xuất đúng số lượng lệnh — lệch thì gửi "Đề xuất đổi lô / báo thiếu" trước']}, 'meta': {}}),
              200, headers: {'content-type': 'application/json; charset=utf-8'})
          : ok({'status': 'ok'});
      await openScreen(tester, () => ShipOutScreen(detail: shipOut()), size: const Size(400, 900));
      expect(find.byKey(const Key('btn-slip')), findsOneWidget);
      expect(tester.widget<ChoiceTile>(find.byKey(const Key('btn-slip'))).selected, isFalse, reason: 'không đánh dấu sẵn');
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.descendant(of: summary(), matching: find.text('Còn thiếu 2 việc: nhận đủ 3 liên phiếu; so hàng với phiếu.')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn-slip')));
      await tester.tap(find.byKey(const Key('btn-match')));
      await tester.pumpAndSettle();
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['receive_px', 'ship'], reason: 'thao tác sau chỉ gửi khi thao tác trước được ghi nhận');
      expect(find.byKey(const Key('blocked-card')), findsOneWidget);
      expect(find.textContaining('hàng trên xe không khớp phiếu xuất kho', findRichText: true), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn-understood')));
      await tester.pumpAndSettle();
      stopTimers();

      // Mở lại sau khi phiếu đã nhận: chỉ còn so hàng, chỉ gửi ship.
      await tester.pageBack();
      await tester.pumpAndSettle();
      server.acts.clear();
      server.onAct = null;
      await openScreen(tester, () => ShipOutScreen(detail: shipOut(px: 'received_by_driver')), size: const Size(400, 900));
      expect(tester.widget<ChoiceTile>(find.byKey(const Key('btn-slip'))).selected, isTrue);
      await tester.tap(find.byKey(const Key('btn-match')));
      await tester.pumpAndSettle();
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts.map((a) => a[1]), ['ship']);
      stopTimers();
    });

    test('hàng đợi: thao tác trước bị từ chối thì thao tác sau không gửi, báo rõ lý do', () async {
      await container.read(sessionProvider.notifier).login(account, 'pw');
      server.onAct = (args) => http.Response(jsonEncode({'data': null, 'error': {'code': 'INVALID_TRANSITION', 'message': 'x'}, 'meta': {}}),
          200, headers: {'content-type': 'application/json; charset=utf-8'});
      QueueItem item(String id, String action, {String? dep, int sec = 0}) => QueueItem(
          id: id, account: account, requestId: 'r1', requestCode: 'KV1-THU-1', action: action, title: action, input: {},
          pendingPhotos: [], ctx: {'op_id': id}, createdAt: DateTime(2026, 12, 24, 8, 0, sec), dependsOn: dep);
      await SyncQueue.instance.enqueue(item('op1', 'start_transit'));
      await SyncQueue.instance.enqueue(item('op2', 'request_stock_in', dep: 'op1', sec: 1));
      await SyncQueue.instance.kick();
      await SyncQueue.instance.kick();
      expect(server.acts.map((a) => a[1]), ['start_transit'], reason: 'không gửi thao tác sau');
      final rejected = SyncQueue.instance.rejectedFor(account);
      expect(rejected.map((i) => i.action), containsAll(['start_transit', 'request_stock_in']));
      expect(rejected.firstWhere((i) => i.action == 'request_stock_in').error,
          'Chưa gửi vì bước "start_transit" chưa được ghi nhận — mở đơn để làm lại');
      stopTimers();
    });
  });

  group('Đợt B — bảng ánh xạ lỗi máy chủ ("Vì sao / Bạn làm gì")', () {
    test('mọi mã lỗi máy chủ có câu tiếng Việt (trừ VALIDATION / CONFLICT: theo từng câu)', () {
      for (final c in ['NOT_FOUND', 'INVALID_TRANSITION', 'FORBIDDEN_ROLE', 'VERSION_CONFLICT', 'LOCKED', 'OP_ID_REUSED',
        'WAITING_COUNTERPART', 'WAITING_SOURCE', 'UPGRADE_REQUIRED']) {
        final b = blockedOfCode(c);
        expect(b, isNotNull, reason: c);
        expect(b!.why.isNotEmpty && b.todo.isNotEmpty, isTrue);
      }
      expect(blockedOfCode('VERSION_CONFLICT')!.then, BlockedThen.reload);
      expect(blockedOfCode('NOT_FOUND')!.then, BlockedThen.toList);
    });

    test('mọi câu máy chủ trong bảng đều được viết lại (không để nguyên câu kỹ thuật)', () {
      for (final m in knownServerSentences) {
        final b = blockedOfMessage(m);
        final i = serverIssueFor(m, b7());
        expect(b != null || i.message != m, isTrue, reason: m);
        for (final bad in ['Lilog', 'VNPOST', 'BTCOM', 'toạ độ']) {
          if (b != null) expect('${b.why} ${b.todo}'.contains(bad), isFalse, reason: '$m → $bad');
          if (b == null) expect(i.message.contains(bad), isFalse, reason: '$m → $bad');
        }
      }
    });

    test('ycbs03.4: bước 6 bị chặn vì tài xế đối tác (người nhận tại bến) chưa có số — câu mới, không còn "đối tác chưa nhập người nhận"', () {
      final b = blockedOfMessage('Tài xế Lê Văn Hoà chưa có số điện thoại — báo vận hành đối tác khai số.')!;
      expect(b.why, 'tài xế Lê Văn Hoà (người nhận tại bến) chưa có số điện thoại.');
      expect(b.todo, startsWith('báo vận hành đối tác khai số cho tài xế đó, rồi bấm lại.'));
      expect(b.then, BlockedThen.stay);
      // Máy chủ cũ (ycbs03.2) vẫn gửi câu cũ: cũng hiện theo cách nói mới.
      final old = blockedOfMessage('Chưa có người nhận tại bến (họ tên, số điện thoại) — báo vận hành đối tác nhập ở bước 3')!;
      expect('${old.why} ${old.todo}', isNot(contains('chưa nhập người nhận')));
      expect(old.todo, startsWith('báo vận hành đối tác khai số'));
    });

    test('từ chối vì vị trí ở bước 8, 11: hiện tại ô lý do (không tự tính khoảng cách)', () {
      final i = serverIssue('Vị trí cách điểm bàn giao tại bến 1834 m (> 500 m): phải ghi lý do');
      expect(i.field, F.reason);
      expect(i.message, 'Máy chủ thấy bạn còn cách điểm bàn giao tại bến 1,8 km — nếu đã tới nơi, chọn lý do rồi bấm lại');
      expect(serverIssue('Cần toạ độ hiện tại tại kho trung chuyển, hoặc ghi lý do').field, F.reason);
      expect(checkForm(actionSpecs['request_handover']!, detail(status: 'picked_up', actions: const ['request_handover']),
          initialState(actionSpecs['request_handover']!, detail(status: 'picked_up', actions: const ['request_handover']))), isEmpty,
          reason: 'ứng dụng không tự chặn theo vị trí');
    });
  });

  group('Đợt B — danh sách việc', () {
    Job job(String status, List<String> actions, {List<String> roles = const ['drv_hn'], int leg = 1}) => Job.fromJson({
          'id': status, 'code': 'KV1-261215-00038', 'leg': leg, 'status': status, 'pickup': {'name': 'Kho tổng BTCOM'},
          'drop_point': {'name': 'Kho Sao Nghệ'}, 'hub': {'partner': 'Sao Nghệ'}, 'actions': actions, 'my_roles': roles,
        });

    test('nhóm: việc mới, cần làm ngay, đang chờ, đã xong; báo thiếu đang chờ kho thì không hiện "Nhận hàng ở kho"', () {
      expect(groupOf(job('hn_assigned', ['accept_hn', 'decline_hn'])), JobGroup.newJob);
      expect(groupOf(job('hn_accepted', ['pick_up', 'report_pickup_diff'])), JobGroup.doNow);
      expect(groupOf(job('hn_accepted', [])), JobGroup.waiting);
      expect(groupOf(job('handed_over', [])), JobGroup.done, reason: 'tài xế XECA giao ở bến xong là xong phần mình');
      final pending = Job.fromJson({
        'id': 'x', 'code': 'KV1-1', 'leg': 1, 'status': 'hn_accepted', 'pickup': {'name': 'Kho'}, 'drop_point': {'name': 'SN'},
        'actions': ['pick_up', 'report_pickup_diff'], 'my_roles': ['drv_hn'], 'shipped_report_no': 1,
        'meta': {'shortage': {'report_no': 1}},
      });
      expect(pending.shortagePending, isTrue);
      expect(primaryAction(pending), isNull);
      expect(waitingChip(pending), 'Chờ kho sửa phiếu');
      expect(cardButton('request_handover'), 'Tôi đã tới bến');
    });

    test('biên bản chênh lệch tại bến: bản đã lưu cũ (chưa có biên bản) → tải lại chi tiết, thẻ đơn không xếp nhầm vào "Đã xong"', () async {
      await container.read(sessionProvider.notifier).login(account, 'pw');
      final stale = detailJson(status: 'awaiting_handover', actions: const []);
      await OfflineStore.saveDetail(account, 'r1', {...stale, 'roles': ['drv_hn']});
      server.myJobs = [
        {'id': 'r1', 'code': 'KV1-THU-1', 'leg': 1, 'status': 'awaiting_stock_in', 'actions': ['confirm_diff_report'], 'my_roles': ['drv_hn']},
      ];
      server.detail = {
        ...detailJson(status: 'awaiting_stock_in', actions: const ['confirm_diff_report'],
            documents: const [tokhai, {'kind': 'bbcl', 'no': 'BB-1', 'status': 'pending', 'step': 9}]),
        'roles': ['drv_hn'],
      };
      final sub = container.listen(pendingDiffReportProvider('r1'), (_, __) {});
      final jobs = await container.read(jobsProvider('active').future);
      final diff = await container.read(pendingDiffReportProvider('r1').future);
      expect(diff, isTrue, reason: 'chi tiết vừa tải lại có biên bản đang chờ');
      expect(primaryAction(jobs.single, pendingDiff: diff), 'confirm_diff_report');
      expect(groupOf(jobs.single, pendingDiff: diff), JobGroup.doNow);
      sub.close();
    });

    test('tìm theo 5 số cuối mã đơn hoặc tên hàng không dấu', () {
      final j = job('hn_accepted', ['pick_up']);
      const g = GoodsSummary(main: 'Nước rửa chén Polar Bear 3,6kg', count: 3, names: ['Nước rửa chén Polar Bear 3,6kg', 'Dầu gội An Mộc']);
      expect(matchesSearch(j, g, '00038'), isTrue);
      expect(matchesSearch(j, g, '38'), isTrue);
      expect(matchesSearch(j, g, '00039'), isFalse);
      expect(matchesSearch(j, g, 'nuoc rua'), isTrue);
      expect(matchesSearch(j, g, 'dau goi'), isTrue);
      expect(foldVi('ĐẶNG Ưu Ổi ỹ'), 'dang uu oi y');
      expect(splitCode('KV1-261215-00038'), (head: 'KV1-261215-', tail: '00038'));
    });

    test('thẻ đơn: tên hàng chính là mặt hàng nặng nhất; máy chủ cũ không có tên hàng thì lấy từ chi tiết đã lưu', () {
      final j = job('hn_accepted', ['pick_up']);
      final g = summaryOf(j, cached: b7());
      expect(g.main, 'Nước rửa chén 3,6kg');
      expect(g.count, 2);
      expect(summaryOf(j).main, isNull, reason: 'không có gì thì hiện điểm đến như trước');
      expect(cardTitle(j, summaryOf(j)).head, 'Kho Sao Nghệ');
    });
  });

  group('Rà đợt A trên giao diện mới (mục D)', () {
    testWidgets('tiêu đề màn không bị cắt trên điện thoại hẹp (xuống dòng, không "…")', (tester) async {
      final screens = <Widget Function()>[
        () => CountScreen(step: 7, detail: b7()),
        () => CountScreen(step: 9, detail: detail()),
        () => ActionFormScreen(spec: actionSpecs['delivery_failed']!, detail: detail(status: 'in_delivery', actions: const ['delivery_failed'])),
        () => ActionFormScreen(spec: actionSpecs['complete']!, detail: detail(status: 'delivered', actions: const ['complete'])),
      ];
      for (final s in screens) {
        // Phông kiểm thử mỗi chữ là một ô vuông rộng bằng cỡ chữ, khoảng 2 lần phông Sora thật: màn 720 điểm ở đây
        // tương đương điện thoại 360 điểm thật. Ảnh chụp trên máy ảo (mục E) kiểm lại bằng phông thật.
        await openScreen(tester, s, size: const Size(720, 900));
        final title = find.byKey(const Key('bar-title'));
        expect(title, findsOneWidget);
        final rp = tester.renderObject<RenderParagraph>(find.descendant(of: title, matching: find.byType(RichText)));
        expect(rp.didExceedMaxLines, isFalse, reason: tester.widget<Text>(title).data);
        expect(tester.widget<Text>(title).overflow, isNot(TextOverflow.ellipsis));
        stopTimers();
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });

    test('nhận thừa: ở kho báo thủ kho; tại bến báo vận hành XECA; giao hàng thì không có câu này', () {
      expect(overNote('pick_up'), '. Nếu nhận thừa thật thì báo thủ kho');
      expect(overNote('receive_handover'), '. Nếu nhận thừa thật thì báo vận hành XECA');
      expect(overNote('deliver'), '');
    });

    test('câu chưa gửi được và không còn số kiểu "02", "03" trong câu cho tài xế', () {
      expect(kNotSent, 'Chưa gửi được. Kiểm tra mạng rồi bấm lại; vẫn không được thì gọi vận hành XECA');
      final texts = [
        for (final s in actionSpecs.values) ...[s.title, s.button, s.hint ?? ''],
        logLabel('archive'),
        for (final st in ['completed', 'archived', 'delivered', 'in_transit']) waitingText(detail(status: st, actions: const [])),
      ];
      for (final t in texts) {
        expect(RegExp(r'\b0[0-9]\b').hasMatch(t), isFalse, reason: t);
      }
    });
  });

  group('Mục 3 — câu báo lỗi "thiếu gì — làm gì"', () {
    test('dòng hàng gọi bằng tên hàng, ghi rõ số nhận và số kho xuất', () {
      final spec = actionSpecs['report_pickup_diff']!;
      final d = b7();
      final s = initialState(spec, d)..lines['l1']!.qty = 198;
      expect(validateForm(spec, d, s), contains('Dòng Nước rửa chén 3,6kg: nhận 198, kho xuất 200 — chọn lý do thiếu'));
      s.lines['l1']!.qty = 201;
      expect(validateForm(spec, d, s),
          contains('Dòng Nước rửa chén 3,6kg: nhận 201, nhiều hơn số kho xuất 200 — sửa lại, không quá 200. '
              'Nếu nhận thừa thật thì báo thủ kho'));
    });

    test('không câu nào dùng mã hàng làm chủ ngữ hay từ kỹ thuật', () {
      final d = RequestDetail.fromJson(detailJson(documents: const []));
      for (final spec in actionSpecs.values) {
        final s = initialState(spec, d)..photos.addAll([for (var i = 0; i < 11; i++) const Photo('/x', 'tokhai')]);
        for (final e in s.lines.values) {
          e.qty = e.qty - 1;
        }
        s.handoverCode = '12';
        s.busTrip = 'x' * 51;
        for (final m in validateForm(spec, d, s)) {
          expect(m, contains(' — '), reason: '${spec.name}: "$m" phải theo mẫu thiếu gì — làm gì');
          for (final bad in ['NRC36', 'ST900', 'GPS', 'Lilog', 'VNPOST', 'BTCOM', 'tham chiếu', 'đồng bộ', 'hợp lệ', 'ký tự']) {
            expect(m.contains(bad), isFalse, reason: '${spec.name}: "$m" còn từ "$bad"');
          }
        }
      }
    });
  });

  group('Mục 9 — dải nhắc việc', () {
    test('đang ở màn nhập: nhắc của đơn khác được giữ lại, của đúng đơn thì vẫn hiện', () {
      const other = PushTarget(requestId: 'r2', title: 'XECA', body: 'Cần làm: Chốt lịch');
      const same = PushTarget(requestId: 'r1', title: 'XECA');
      expect(holdsForForm(other, 'r1'), isTrue);
      expect(holdsForForm(same, 'r1'), isFalse);
      expect(holdsForForm(other, null), isFalse, reason: 'không ở màn nhập thì hiện bình thường');
    });

    testWidgets('màn nhập mở thì ghi nhận đơn đang nhập, đóng thì bỏ', (tester) async {
      await openForm(tester, 'refuse_handover', detail(actions: const ['receive_handover', 'refuse_handover']));
      expect(FormFocus.requestId.value, 'r1');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(FormFocus.requestId.value, isNull);
    });

    testWidgets('dòng báo nằm ở đầu màn hình, không đè nút xác nhận ở đáy', (tester) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => TopNoticeHost(child: child!),
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: FilledButton(key: const Key('nut-day'), onPressed: () {}, child: const Text('Xác nhận')),
        ),
      ));
      TopNotice.show('XECA · KV1-THU-1 — Cần làm: Nhận hàng tại bến', actionLabel: 'Xem', onAction: () {});
      await tester.pump();
      final notice = tester.getRect(find.byKey(const Key('top-notice')));
      final button = tester.getRect(find.byKey(const Key('nut-day')));
      expect(notice.bottom, lessThan(button.top));
      expect(find.byKey(const Key('nut-day')).hitTestable(), findsOneWidget);
      TopNotice.hide();
      await tester.pump();
      expect(find.byKey(const Key('top-notice')), findsNothing);
    });
  });

  group('Mục 10, 11 — màn chi tiết và nhật ký', () {
    test('chưa tới lượt: ghi rõ đang chờ ai làm gì', () {
      expect(waitingText(detail(status: 'awaiting_handover', actions: const [])), 'Đang chờ tài xế Sao Nghệ nhận hàng tại bến.');
      expect(waitingText(detail(status: 'scheduled', actions: const [])), 'Đang chờ vận hành XECA phân công tài xế XECA.');
      expect(waitingText(detail(status: 'hn_accepted', actions: const [], documents: const [])),
          'Đang chờ kho tổng xuất kho, sau đó tài xế XECA nhận hàng.');
      expect(waitingText(detail(status: 'awaiting_stock_in', actions: const [])), 'Đang chờ vận hành kho Sao Nghệ nhập kho.');
      for (final st in ['waiting_confirm', 'confirmed', 'rejected', 'scheduled', 'hn_assigned', 'hn_accepted', 'picked_up',
        'awaiting_handover', 'handover_refused', 'handed_over', 'in_transit', 'awaiting_stock_in', 'closed', 'assigned', 'shipped',
        'delivered', 'returned', 'completed', 'archived', 'cancelled']) {
        expect(waitingText(detail(status: st, actions: const [])), isNot(contains('Chưa có việc cần làm')), reason: st);
      }
    });

    test('"Xác nhận biên bản chênh lệch" chỉ hiện khi có biên bản đang chờ', () {
      final none = detail(status: 'handed_over', actions: const ['confirm_diff_report']);
      expect(visibleActions(none), isEmpty);
      final pending = detail(status: 'handed_over', actions: const ['confirm_diff_report'],
          documents: const [tokhai, {'kind': 'bbcl', 'no': 'BBCL-1', 'status': 'pending', 'step': 9}]);
      expect(visibleActions(pending).map((s) => s.name), ['confirm_diff_report']);
      final confirmed = detail(status: 'closed', actions: const ['confirm_diff_report'],
          documents: const [tokhai, {'kind': 'bbcl', 'no': 'BBCL-1', 'status': 'confirmed', 'step': 9}]);
      expect(visibleActions(confirmed), isEmpty);
    });

    test('nhật ký: mọi thao tác có nhãn tiếng Việt, không hiện tên kỹ thuật', () {
      const serverActions = ['ingest', 'dispatch', 'source_update', 'source_cancel', 'lilog_shipped', 'lilog_adjusted',
        'lilog_lot_updated', 'lilog_shortage_declined', 'pickup_shortage', 'pickup_empty', 'system_notify', 'confirm', 'reject',
        'reassign_sn', 'set_receiver', 'schedule', 'assign_hn', 'accept_hn', 'decline_hn', 'pick_up', 'report_pickup_diff',
        'request_handover', 'receive_handover', 'confirm_diff_report', 'refuse_handover', 'start_transit', 'request_stock_in',
        'stock_in', 'report_weight_diff', 'propose_lot_change', 'assign_trip', 'unassign_trip', 'print_px', 'receive_px',
        'set_packs', 'ship', 'deliver', 'delivery_failed', 'return_to_warehouse', 'complete', 'archive', 'receive_copy3', 'add_note'];
      for (final a in serverActions) {
        expect(logLabel(a), isNot('Cập nhật đơn'), reason: '$a chưa có nhãn riêng');
        expect(logLabel(a).contains('_'), isFalse);
      }
      expect(logLabel('lilog_shipped'), 'Kho tổng đã xuất kho — có tờ khai');
      expect(logLabel('assign_hn'), 'Phân công tài xế XECA');
      expect(logLabel('thao_tac_moi_cua_may_chu'), 'Cập nhật đơn', reason: 'thao tác lạ cũng không hiện tên kỹ thuật');
    });
  });
}
