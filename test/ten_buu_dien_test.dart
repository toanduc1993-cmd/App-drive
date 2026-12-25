// 1.3.0+21 — tên bưu điện chặng 2: tên trống hoặc đúng bằng "Bưu điện" thì ghép xã lấy từ địa chỉ (cùng quy tắc postName ở máy chủ).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/job_view.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/screens/jobs/action_form_screen.dart';
import 'package:xeca_driver/screens/jobs/done_screen.dart';
import 'package:xeca_driver/screens/jobs/jobs_screen.dart';

Map<String, dynamic> drop(String? name, String? address) => {if (name != null) 'name': name, if (address != null) 'address': address};

Job job(Map<String, dynamic> dp, {int leg = 2, String id = 'r1'}) => Job.fromJson({
      'id': id, 'code': 'KV2-261225-0050${id.substring(1)}', 'leg': leg, 'status': 'shipped', 'status_text': 'Đã xuất kho',
      'pickup': {'name': 'Kho Sao Nghệ'}, 'drop_point': dp, 'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
      'actions': ['deliver', 'delivery_failed'], 'my_roles': ['drv_sn'], 'total_weight': 5,
    });

RequestDetail detail(Map<String, dynamic> dp) => RequestDetail.fromJson({
      'request': {'id': 'r3', 'code': 'KV2-THU-00003', 'leg': 2, 'status': 'shipped', 'version': 6, 'meta': {}, 'drop_point': dp},
      'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
      'lines': [{'id': 'p1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 60, 'lot': '0516B'}],
      'checkpoints': [{'step': 17, 'action': 'ship', 'actor': 'taixe.sn', 'lines': [{'request_line': 'p1', 'qty': 60}]}],
      'documents': [{'kind': 'px', 'no': 'PX-78', 'status': 'received_by_driver', 'step': 17}],
      'driver_actions': ['deliver', 'delivery_failed'],
    });

String pn(String? name, String? address) => postName(Place.fromJson(drop(name, address)));

void main() {
  setUpAll(() => AppConfig.init(env: Environment.dev));

  group('quy tắc (giống các ca kiểm thử postName ở máy chủ)', () {
    test('tên đúng bằng "Bưu điện": ghép xã lấy từ địa chỉ', () {
      expect(pn('Bưu điện', 'Thôn 3, Xã Vạn An, Huyện Yên Phong, Bắc Ninh'), 'Bưu điện Xã Vạn An');
      expect(pn(' bưu điện ', 'Phường Bến Thủy, TP Vinh, Nghệ An'), 'Bưu điện Phường Bến Thủy');
      expect(pn('Bưu điện', 'Số 5, Thị trấn Quán Hành, Nghi Lộc'), 'Bưu điện Thị trấn Quán Hành');
      expect(pn('Bưu điện', 'Thôn 2, X. Nghi Long, Nghi Lộc'), 'Bưu điện X. Nghi Long');
    });
    test('tên trống hoặc không có tên: cũng ghép xã', () {
      expect(pn('', 'Xã Đông Thành, Thanh Hóa'), 'Bưu điện Xã Đông Thành');
      expect(pn(null, 'Xã Đông Thành, Thanh Hóa'), 'Bưu điện Xã Đông Thành');
    });
    test('không tách được xã: ghép cả địa chỉ; không có địa chỉ: "Bưu điện"', () {
      expect(pn('Bưu điện', '12 Lê Lợi, TP Vinh'), 'Bưu điện 12 Lê Lợi, TP Vinh');
      expect(pn('Bưu điện', ''), 'Bưu điện');
      expect(pn(null, null), 'Bưu điện');
    });
    test('tên đã đầy đủ: giữ nguyên; chặng 1 (về kho) không đổi', () {
      expect(pn('Bưu điện Nghi Lộc', 'Xã Nghi Long'), 'Bưu điện Nghi Lộc');
      expect(dropName(job(drop('Kho Sao Nghệ', 'Xã Nghi Long'), leg: 1)), 'Kho Sao Nghệ');
      expect(dropName(job(drop('Bưu điện', 'Xã Vạn An, Bắc Ninh'))), 'Bưu điện Xã Vạn An');
    });
  });

  testWidgets('danh sách: hai đơn bưu điện khác xã hiện hai tên khác nhau; ô tìm tìm được theo xã', (tester) async {
    final a = job(drop('Bưu điện', 'Thôn 3, Xã Vạn An, Bắc Ninh'), id: 'r1');
    final b = job(drop('Bưu điện', 'Xóm 2, Xã Nghi Long, Nghi Lộc, Nghệ An'), id: 'r2');
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: Column(children: [JobCard(job: a), JobCard(job: b)]))))));
    expect(find.text('Bưu điện Xã Vạn An'), findsOneWidget);
    expect(find.text('Bưu điện Xã Nghi Long'), findsOneWidget);
    final g = summaryOf(a);
    expect(matchesSearch(a, g, 'van an'), isTrue);
    expect(matchesSearch(b, summaryOf(b), 'van an'), isFalse);
    expect(matchesSearch(b, summaryOf(b), 'nghi long'), isTrue);
  });

  Future<void> pump(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: w)));
    await tester.pumpAndSettle();
  }

  final dp = drop('Bưu điện', 'Thôn 3, Xã Vạn An, Huyện Yên Phong, Bắc Ninh');

  testWidgets('màn giao và màn không giao được: tên bưu điện kèm xã', (tester) async {
    await pump(tester, ActionFormScreen(spec: actionSpecs['deliver']!, detail: detail(dp)));
    expect(find.text('Bưu điện Xã Vạn An'), findsOneWidget);
    await pump(tester, ActionFormScreen(key: const Key('f'), spec: actionSpecs['delivery_failed']!, detail: detail(dp)));
    expect(find.textContaining('Bưu điện Xã Vạn An · đơn'), findsOneWidget);
  });

  testWidgets('màn "Xong" chặng 2: dòng dưới tiêu đề có tên bưu điện kèm xã', (tester) async {
    await pump(tester, DoneScreen(action: 'delivery_failed', detail: detail(dp)));
    expect(tester.widget<Text>(find.byKey(const Key('done-sub'))).data, contains('Bưu điện Xã Vạn An'));
    await pump(tester, DoneScreen(key: const Key('d2'), action: 'ship', detail: detail(dp)));
    expect(find.text('Giao cho Bưu điện Xã Vạn An'), findsOneWidget);
  });
}
