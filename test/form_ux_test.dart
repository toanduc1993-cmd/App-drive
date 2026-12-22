// 1.1.2+10 — gỡ các chỗ tài xế "bấm mà không đi tiếp" (anh Toàn, 22/12/2026). Kiểm thử giao diện cho các mục:
//   1. còn lỗi → cuộn tới chỗ lỗi, dòng đỏ ngay trên nút ghi lỗi đầu tiên + "và N lỗi khác", cả lỗi máy chủ trả về;
//   2. lỗi báo tại ô (chữ đỏ ngay dưới), cuộn tới ô thiếu ĐẦU TIÊN;
//   4. ô số: để trống = số tham chiếu, chỉ nhận số, nút − / +;
//   5. nút "Đủ hàng, đúng số" / "Có dòng thiếu / lệch";
//   6. bước 7 lệch số → nút "Báo thiếu hàng cho kho", mang theo số đã nhập;
//   7. ảnh đang tải không khoá nút xác nhận — thao tác vào hàng chờ cùng ảnh.
// Kèm kiểm thử thuần cho mục 3 (câu chữ), 8 (khoảng cách), 9 (giữ nhắc việc của đơn khác), 10 và 11 (nhãn).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/labels.dart';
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
  Map? geo,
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
      if (geo != null) 'geo': geo,
    };

RequestDetail detail({String status = 'awaiting_handover', List<String> actions = const ['receive_handover'],
        List<Map> documents = const [tokhai], Map? geo}) =>
    RequestDetail.fromJson(detailJson(status: status, actions: actions, documents: documents, geo: geo));

RequestDetail b7() => detail(status: 'hn_accepted', actions: const ['pick_up', 'report_pickup_diff']);

http.Response ok(Object data) => http.Response(jsonEncode({'data': data, 'error': null, 'meta': {}}), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

/// Máy chủ giả: đăng nhập, hồ sơ, thao tác (trả lời tuỳ ca), tải ảnh (mặc định mất mạng).
class FakeServer {
  http.Response Function(List<dynamic> args)? onAct;
  final acts = <List<dynamic>>[];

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
    if (path.endsWith('/upload')) throw const SocketException('mất mạng');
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
    SyncQueue.keepPhotoOverride = (f) async => f.path;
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
  String fieldText(WidgetTester tester, String id) => tester.widget<TextField>(find.byKey(Key('qty-$id'))).controller!.text;

  group('Mục 1, 2 — báo lỗi tại chỗ, cuộn tới ô thiếu đầu tiên, dòng đỏ trên nút', () {
    testWidgets('bấm xác nhận khi còn thiếu: dòng đỏ trên nút ghi lỗi đầu tiên + "và N lỗi khác", cuộn tới ô thiếu ĐẦU TIÊN', (tester) async {
      final d = detail();
      await openForm(tester, 'receive_handover', d);
      final spec = actionSpecs['receive_handover']!;
      final issues = checkForm(spec, d, initialState(spec, d));
      expect(issues.map((i) => i.field), [F.handoverCode, F.photo('goods')], reason: 'xếp theo thứ tự ô từ trên xuống');
      expect(summary(), findsNothing);

      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(summary().hitTestable(), findsOneWidget);
      expect(find.descendant(of: summary(), matching: find.text('${issues.first.message} (và 1 lỗi khác)')), findsOneWidget);
      // Ô mã bàn giao (ô thiếu đầu tiên) đã được cuộn vào tầm nhìn, chữ đỏ nằm ngay dưới ô.
      final codeError = find.descendant(
          of: find.ancestor(of: find.text('Mã bàn giao (6 số, do tài xế XECA đọc)'), matching: find.byType(TextField)),
          matching: find.text('Chưa nhập mã bàn giao — nhờ tài xế XECA đọc mã 6 số'));
      expect(codeError.hitTestable(), findsOneWidget);
      // Mục ảnh cũng có chữ đỏ tại chỗ (ở dưới, chưa cần nằm trong tầm nhìn).
      expect(find.text('Chưa chụp ảnh hàng — bấm "Ảnh hàng" để chụp'), findsOneWidget);
      // Không còn khối lỗi dồn ở cuối trang cho các lỗi đã báo tại ô.
      expect(find.textContaining('• '), findsNothing);
    });

    testWidgets('sửa xong ô nào thì dấu đỏ ở ô đó mất ngay; bấm dòng đỏ thì cuộn tới ô thiếu còn lại', (tester) async {
      await openForm(tester, 'receive_handover', detail());
      await tester.tap(submit());
      await tester.pumpAndSettle();
      await tester.enterText(
          find.ancestor(of: find.text('Mã bàn giao (6 số, do tài xế XECA đọc)'), matching: find.byType(TextField)), '12345');
      await tester.pumpAndSettle();
      expect(find.text('Mã bàn giao phải đủ 6 số — hỏi lại tài xế XECA'), findsOneWidget);
      await tester.enterText(
          find.ancestor(of: find.text('Mã bàn giao (6 số, do tài xế XECA đọc)'), matching: find.byType(TextField)), '123456');
      await tester.pumpAndSettle();
      expect(find.textContaining('mã bàn giao'), findsNothing, reason: 'ô mã đã đủ');
      expect(find.descendant(of: summary(), matching: find.text('Chưa chụp ảnh hàng — bấm "Ảnh hàng" để chụp')), findsOneWidget);
      await tester.tap(summary());
      await tester.pumpAndSettle();
      expect(find.text('Ảnh hàng (phải có)').hitTestable(), findsOneWidget, reason: 'cuộn tới nút ảnh còn thiếu');
    });

    testWidgets('lỗi máy chủ trả về: gắn vào đúng ô, câu lạ thì vào khối lỗi, dòng đỏ trên nút đếm đủ', (tester) async {
      server.onAct = (_) => http.Response(
          jsonEncode({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': 'VALIDATION',
            'details': ['Mã bàn giao không đúng', 'Đơn đang được vận hành kiểm tra']}, 'meta': {}}),
          200, headers: {'content-type': 'application/json; charset=utf-8'});
      await openForm(tester, 'receive_handover', detail());
      await tester.enterText(
          find.ancestor(of: find.text('Mã bàn giao (6 số, do tài xế XECA đọc)'), matching: find.byType(TextField)), '123456');
      await tapReal(tester, find.text('Ảnh hàng (phải có)'));
      expect(api.uploads, 1);
      await tapReal(tester, submit());
      await tester.pumpAndSettle();

      expect(server.acts, hasLength(1), reason: 'kiểm trên máy đã qua, lỗi là của máy chủ');
      expect(find.text('Mã bàn giao chưa đúng — hỏi lại tài xế XECA rồi nhập lại').hitTestable(), findsWidgets);
      expect(find.text('• Đơn đang được vận hành kiểm tra'), findsOneWidget);
      expect(
          find.descendant(of: summary(), matching: find.text('Mã bàn giao chưa đúng — hỏi lại tài xế XECA rồi nhập lại (và 1 lỗi khác)')),
          findsOneWidget);
      expect(find.byType(ActionFormScreen), findsOneWidget, reason: 'vẫn ở màn nhập để sửa');
    });
  });

  group('Mục 4 — ô số', () {
    testWidgets('để trống = giữ số tham chiếu; chỉ nhận số; nút − / + lớn, không vượt số tham chiếu', (tester) async {
      await openForm(tester, 'receive_handover', detail());
      expect(fieldText(tester, 'l1'), '200');

      await tester.enterText(find.byKey(const Key('qty-l1')), '');
      await tester.pumpAndSettle();
      expect(find.text('Lý do thiếu / lệch (phải ghi)'), findsNothing, reason: 'ô trống không bị coi là lệch');
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.textContaining('Dòng Nước rửa chén'), findsNothing, reason: 'ô trống không sinh lỗi dòng');

      await tester.enterText(find.byKey(const Key('qty-l1')), '19a-8');
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'l1'), '198', reason: 'chữ và dấu bị bỏ, chỉ còn số');
      expect(find.text('Lý do thiếu / lệch (phải ghi)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('qty-plus-l1')));
      await tester.tap(find.byKey(const Key('qty-plus-l1')));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'l1'), '200');
      expect(tester.widget<IconButton>(find.byKey(const Key('qty-plus-l1'))).onPressed, isNull, reason: 'không cộng quá số tham chiếu');
      await tester.tap(find.byKey(const Key('qty-minus-l1')));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'l1'), '199');
      expect(tester.getSize(find.byKey(const Key('qty-minus-l1'))).width, greaterThanOrEqualTo(48));
    });

    test('ô trống trả về số tham chiếu, không phải -1', () {
      expect(qtyFromText('', 200), 200);
      expect(qtyFromText('  ', 200), 200);
      expect(qtyFromText('198', 200), 198);
      expect(qtyFromText('1,5', 2.5), 1.5);
      expect(qtyFromText(',', 200), isNull, reason: 'chưa thành số: giữ số đang có');
    });
  });

  group('Mục 5 — "Đủ hàng, đúng số"', () {
    for (final action in ['pick_up', 'receive_handover', 'deliver']) {
      testWidgets('$action: có nút "Đủ hàng, đúng số"', (tester) async {
        await openForm(tester, action, action == 'pick_up' ? b7() : detail());
        expect(find.byKey(const Key('btn-all-ok')), findsOneWidget);
      });
    }

    testWidgets('bấm thì mọi dòng về số tham chiếu và danh sách thu gọn; "Có dòng thiếu / lệch" mở lại', (tester) async {
      await openForm(tester, 'receive_handover', detail());
      await tester.enterText(find.byKey(const Key('qty-l2')), '58');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('btn-all-ok')));
      await tester.tap(find.byKey(const Key('btn-all-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lines-all-ok')), findsOneWidget);
      expect(find.text('Đủ hàng, đúng số — 2 dòng'), findsOneWidget);
      expect(find.byKey(const Key('qty-l1')), findsNothing, reason: 'danh sách đã thu gọn');

      await tester.tap(find.byKey(const Key('btn-has-diff')));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'l1'), '200');
      expect(fieldText(tester, 'l2'), '60', reason: 'số đã sửa trước đó được đặt lại bằng số tham chiếu');
      expect(find.text('Lý do thiếu / lệch (phải ghi)'), findsNothing);
    });

    testWidgets('màn báo thiếu và màn xuất kho đúng lô không có nút này', (tester) async {
      await openForm(tester, 'report_pickup_diff', b7());
      expect(find.byKey(const Key('btn-all-ok')), findsNothing);
    });
  });

  group('Mục 6 — bước 7 lệch số', () {
    testWidgets('số khác số kho xuất: hiện ngay "Báo thiếu hàng cho kho", sang màn báo thiếu mang theo số đã nhập', (tester) async {
      await openForm(tester, 'pick_up', b7());
      expect(find.byKey(const Key('btn-report-shortage')), findsNothing);
      expect(submit(), findsOneWidget);

      await tester.enterText(find.byKey(const Key('qty-l1')), '198');
      await tester.pumpAndSettle();
      expect(find.text('Số nhận khác số kho đã xuất'), findsOneWidget);
      expect(find.byKey(const Key('btn-report-shortage')), findsOneWidget);
      expect(submit(), findsNothing, reason: 'nút đáy màn cũng đổi thành lối đi tiếp, không còn nút bấm mà không đi');
      expect(find.byKey(const Key('btn-report-shortage-bottom')).hitTestable(), findsOneWidget);
      expect(find.text('Lý do thiếu / lệch (phải ghi)'), findsNothing, reason: 'lý do ghi ở màn báo thiếu');

      await tester.tap(find.byKey(const Key('btn-report-shortage-bottom')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Báo thiếu hàng cho kho'), findsOneWidget);
      expect(fieldText(tester, 'l1'), '198', reason: 'mang theo số đã nhập');
      expect(fieldText(tester, 'l2'), '60');
      expect(find.text('Lý do thiếu / lệch (phải ghi)'), findsOneWidget);
    });

    testWidgets('sửa lại cho đủ thì nút xác nhận trở lại', (tester) async {
      await openForm(tester, 'pick_up', b7());
      await tapReal(tester, find.byKey(const Key('qty-minus-l1')));
      expect(find.byKey(const Key('btn-report-shortage-bottom')), findsOneWidget);
      await tapReal(tester, find.byKey(const Key('qty-plus-l1')));
      expect(find.byKey(const Key('btn-report-shortage-bottom')), findsNothing);
      expect(submit(), findsOneWidget);
    });
  });

  group('Mục 7 — ảnh đang tải không khoá nút xác nhận', () {
    testWidgets('ảnh chưa tải xong: vẫn bấm xác nhận được, thao tác vào hàng chờ đồng bộ cùng ảnh', (tester) async {
      final hold = Completer<void>();
      api = FakeApi(hold: hold);
      container.dispose();
      container = ProviderContainer(overrides: [xecaApiProvider.overrideWith((ref) => api)]);
      await openForm(tester, 'pick_up', b7());

      await tapReal(tester, find.text('Ảnh hàng (phải có)'));
      expect(api.uploads, 1);
      expect(find.byKey(const Key('photo-uploading-note')), findsOneWidget);
      expect(find.text('Đang gửi ảnh ở nền — bạn vẫn bấm xác nhận được'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit()).onPressed, isNotNull, reason: 'ảnh đang tải KHÔNG khoá nút');
      expect(find.descendant(of: submit(), matching: find.text('Xác nhận đã nhận hàng')), findsOneWidget);

      await tapReal(tester, submit());

      expect(find.byType(ActionFormScreen), findsNothing, reason: 'không bắt tài xế đứng chờ ảnh');
      final queued = SyncQueue.instance.pendingFor(account, 'r1');
      expect(queued, hasLength(1));
      expect(queued.single.action, 'pick_up');
      expect(queued.single.pendingPhotos, hasLength(1), reason: 'ảnh đi cùng thao tác trong hàng chờ');
      expect(queued.single.pendingPhotos.single['kind'], 'goods');
      expect(File('${queued.single.pendingPhotos.single['path']}').existsSync(), isTrue, reason: 'tệp ảnh còn để hàng chờ gửi');
      expect(SyncQueue.instance.sendingPhotos(account, 'r1'), isTrue);
      expect(TopNotice.current.value?.text, 'Đã ghi nhận: Nhận hàng tại kho tổng — đang gửi ảnh ở nền');
      expect(server.acts, isEmpty, reason: 'thao tác chỉ gửi sau khi ảnh lên xong');

      // Ảnh tải xong sau khi đã bấm: màn nhập không xoá tệp của hàng chờ.
      hold.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(File('${queued.single.pendingPhotos.single['path']}').existsSync(), isTrue);
      stopTimers();
    });

    testWidgets('ảnh tải xong trước khi bấm: gửi thẳng như cũ, kèm đường dẫn ảnh', (tester) async {
      await openForm(tester, 'pick_up', b7());
      await tapReal(tester, find.text('Ảnh hàng (phải có)'));
      expect(find.byKey(const Key('photo-uploading-note')), findsNothing);
      await tapReal(tester, submit());
      await tester.pumpAndSettle();
      expect(server.acts, hasLength(1));
      expect(((server.acts.single[2] as Map)['photos'] as List).single['url'], '/attachments/anh-1.jpg');
      expect(SyncQueue.instance.pendingCount, 0);
      expect(find.byType(ActionFormScreen), findsNothing);
      expect(TopNotice.current.value?.text, 'Đã ghi nhận: Nhận hàng tại kho tổng');
      stopTimers();
    });
  });

  group('Mục 3 — câu báo lỗi "thiếu gì — làm gì"', () {
    test('dòng hàng gọi bằng tên hàng, ghi rõ số nhận và số kho xuất', () {
      final spec = actionSpecs['report_pickup_diff']!;
      final d = b7();
      final s = initialState(spec, d)..lines['l1']!.qty = 198;
      expect(validateForm(spec, d, s), contains('Dòng Nước rửa chén 3,6kg: nhận 198, kho xuất 200 — ghi lý do thiếu'));
      s.lines['l1']!.qty = 201;
      expect(validateForm(spec, d, s),
          contains('Dòng Nước rửa chén 3,6kg: nhận 201, nhiều hơn số kho xuất 200 — sửa lại, không quá 200'));
    });

    test('không câu nào dùng mã hàng làm chủ ngữ hay từ kỹ thuật', () {
      final d = RequestDetail.fromJson(detailJson(documents: const [], geo: {
        'station': {'lat': 20.96, 'lng': 105.84}, 'warehouse': {'lat': 18.67, 'lng': 105.68}, 'radius_m': 500,
      }));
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

  group('Mục 8 — tự tính khoảng cách ở bước 8, 11', () {
    final geo = {'station': {'lat': 20.9620, 'lng': 105.8420}, 'warehouse': {'lat': 18.6700, 'lng': 105.6800}, 'radius_m': 500};

    test('ngoài 500 m: phải ghi lý do, câu giải thích nói rõ đang cách bao xa', () {
      final spec = actionSpecs['request_handover']!;
      final d = detail(status: 'picked_up', actions: const ['request_handover'], geo: geo);
      final s = initialState(spec, d)
        ..lat = 20.9800
        ..lng = 105.8420; // cách khoảng 2 km về phía bắc
      final g = geoCheck(spec, d, s)!;
      expect(g.far, isTrue);
      expect(g.distanceM, closeTo(2001, 15));
      expect(geoExplain(g), startsWith('Bạn đang cách điểm bàn giao tại bến khoảng 2,0 km (chỉ được gửi trong vòng 500 m).'));
      final issues = checkForm(spec, d, s);
      expect(issues.single.field, F.reason);
      expect(issues.single.message, 'Bạn đang cách điểm bàn giao tại bến khoảng 2,0 km — ghi lý do vào ô "Lý do"');
      s.reason = 'Bến cấm xe tải, bàn giao ở cổng phụ';
      expect(checkForm(spec, d, s), isEmpty);
    });

    test('trong 500 m: không hỏi lý do; bước 11 tính theo kho trung chuyển', () {
      final spec = actionSpecs['request_stock_in']!;
      final d = detail(status: 'in_transit', actions: const ['request_stock_in'], geo: geo);
      final s = initialState(spec, d)
        ..lat = 18.6710
        ..lng = 105.6805;
      final g = geoCheck(spec, d, s)!;
      expect(g.label, 'kho Sao Nghệ');
      expect(g.far, isFalse);
      expect(geoExplain(g), isNull);
      expect(checkForm(spec, d, s), isEmpty);
    });

    test('chưa lấy được vị trí: báo tại dòng vị trí, ghi lý do thì gửi được', () {
      final spec = actionSpecs['request_handover']!;
      final d = detail(status: 'picked_up', actions: const ['request_handover'], geo: geo);
      final s = initialState(spec, d);
      expect(checkForm(spec, d, s).single.field, F.gps);
      s.reason = 'Máy không bắt được định vị';
      expect(checkForm(spec, d, s), isEmpty);
    });

    test('máy chủ chưa gửi toạ độ: ứng dụng không tự chặn; câu từ chối của máy chủ được gắn vào ô lý do', () {
      final spec = actionSpecs['request_handover']!;
      final d = detail(status: 'picked_up', actions: const ['request_handover']);
      expect(geoCheck(spec, d, initialState(spec, d)), isNull);
      expect(checkForm(spec, d, initialState(spec, d)), isEmpty);
      final i = serverIssue('Vị trí cách điểm bàn giao tại bến 1834 m (> 500 m): phải ghi lý do');
      expect(i.field, F.reason);
      expect(i.message, 'Bạn đang cách điểm bàn giao tại bến khoảng 1,8 km (chỉ được gửi trong vòng 500 m) — ghi lý do vào ô "Lý do"');
      expect(serverIssue('Cần toạ độ hiện tại tại kho trung chuyển, hoặc ghi lý do').field, F.gps);
      expect(serverIssue('Bắt buộc ảnh hàng').field, F.photo('goods'));
      expect(serverIssue('Câu máy chủ chưa biết').field, isNull);
    });

    testWidgets('màn bước 8 hiện câu giải thích cạnh ô lý do trước khi gửi', (tester) async {
      await openForm(tester, 'request_handover', detail(status: 'picked_up', actions: const ['request_handover'], geo: geo));
      expect(find.byKey(const Key('geo-explain')), findsOneWidget);
      expect(find.textContaining('Máy chưa lấy được vị trí nên chưa biết bạn đã tới điểm bàn giao tại bến chưa'), findsOneWidget);
    });

    testWidgets('đang ở xa: hiện khoảng cách và bắt ghi lý do ngay trên máy, chưa gửi lên máy chủ', (tester) async {
      position = (lat: 20.9800, lng: 105.8420);
      await openForm(tester, 'request_handover', detail(status: 'picked_up', actions: const ['request_handover'], geo: geo));
      expect(find.textContaining('Bạn đang cách điểm bàn giao tại bến khoảng 2,0 km (chỉ được gửi trong vòng 500 m)'), findsOneWidget);
      expect(find.text('Lý do (phải ghi)'), findsOneWidget);
      await tapReal(tester, submit());
      expect(server.acts, isEmpty, reason: 'không chờ máy chủ từ chối');
      expect(find.text('Bạn đang cách điểm bàn giao tại bến khoảng 2,0 km — ghi lý do vào ô "Lý do"'), findsWidgets);
      await tester.enterText(find.ancestor(of: find.text('Lý do (phải ghi)'), matching: find.byType(TextField)), 'Bến cấm xe, giao ở cổng phụ');
      await tester.pump();
      await tapReal(tester, submit());
      expect(server.acts, hasLength(1));
      expect((server.acts.single[2] as Map)['reason'], 'Bến cấm xe, giao ở cổng phụ');
      stopTimers();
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
      await openForm(tester, 'receive_handover', detail());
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
