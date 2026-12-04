// YCBS-03 đợt 3, Gói D — khối người nhận / người giao trên ứng dụng (xecakhovan/docs/xeca/spec/SPEC-ycbs03-dot3-goi-D-nguoi-nhan.md)
// và Gói J phần ứng dụng (nút "Báo thiếu hàng", mục 8.3).
// Tệp mẫu test/fixtures/dot3-goi-d/receiver_blocks.json do máy chủ sinh (xecakhovan test_receiver.js, lib/receiver.js build) —
// kiểm thử XECA so tệp này với hàm máy chủ khi chạy cạnh mã ứng dụng.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/screens/jobs/job_detail_screen.dart';
import 'package:xeca_driver/services/offline_store.dart';

Map<String, dynamic> blocks() =>
    jsonDecode(File('test/fixtures/dot3-goi-d/receiver_blocks.json').readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> detail({required Map<String, dynamic>? block, String status = 'hn_accepted', int leg = 1}) => {
      'request': {
        'id': 'r1', 'code': 'KV1-1', 'leg': leg, 'status': status, 'version': 3, 'meta': {}, 'receiver_phone': '0912000000',
        'drop_point': {'name': 'Bưu điện TP Vinh', 'contact_name': 'Lê Văn Nam', 'contact_phone': '0912345678'},
      },
      'roles': ['drv_hn'],
      'lines': [],
      'checkpoints': [],
      'driver_actions': [],
      'counterpart': {'name': 'Anh Nam', 'phone': '0912000000'},
      if (block != null) 'receiver_block': block,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Gói D — đọc khối người nhận do máy chủ dựng', () {
    test('chặng 1, tài xế XECA: người nhận là tài xế đối tác tại bến, có số gọi, có mốc đổi người nhận', () {
      final b = ReceiverBlock.fromJson(blocks()['leg1_xeca_driver'])!;
      expect([b.receiver.kind, b.receiver.name, b.receiver.phone, b.receiver.address, b.missing],
          ['partner_driver', 'Phạm Văn Đức (Sao Nghệ)', '0901000020', 'Bến xe Bắc Vinh', false]);
      expect(b.changedAt, DateTime.parse('2026-12-04T03:00:00.000Z'));
      expect(b.deliverer, isNull);
    });

    test('chặng 1, tài xế đối tác: kho trung chuyển nhận (người nhận, số) và người giao là tài xế XECA', () {
      final b = ReceiverBlock.fromJson(blocks()['leg1_partner_driver'])!;
      expect([b.receiver.kind, b.receiver.name, b.receiver.person, b.receiver.phone], ['hub', 'Kho Nghi Lộc', 'Chị Mai', '0238000111']);
      expect([b.deliverer!.kind, b.deliverer!.name, b.deliverer!.phone], ['deliverer', 'Nguyễn Văn Hải (XECA)', '0901000019']);
    });

    test('thiếu người nhận: cờ missing; chặng 2: người nhận tại bưu điện, ghi chú', () {
      expect(ReceiverBlock.fromJson(blocks()['leg1_missing'])!.missing, true);
      final b = ReceiverBlock.fromJson(blocks()['leg2_post'])!;
      expect([b.receiver.kind, b.receiver.name, b.receiver.phone, b.receiver.note], ['post', 'Lê Văn Nam', '0912345678', 'Giờ hành chính']);
    });

    test('đơn đóng: máy chủ không gửi số điện thoại', () {
      expect(ReceiverBlock.fromJson(blocks()['leg2_closed'])!.receiver.phone, isNull);
    });

    test('máy chủ tắt thiết lập (không có receiver_block): như bản cũ — dùng thẻ người nhận tại bến cũ', () {
      final d = RequestDetail.fromJson(detail(block: null));
      expect(d.receiverBlock, isNull);
      expect(d.counterpart!.name, 'Anh Nam');
      expect(RequestDetail.fromJson(detail(block: blocks()['leg1_xeca_driver'] as Map<String, dynamic>)).receiverBlock, isNotNull);
    });
  });

  group('Gói D — đơn đóng không giữ số điện thoại trên máy (6.2.3, tiêu chí 3)', () {
    const account = 'taixe.xeca';
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      AppConfig.init(env: Environment.dev);
    });

    test('scrubPhones bỏ mọi số: khối người nhận, người giao, người nhận tại bến cũ, điểm giao; giữ họ tên', () {
      final out = OfflineStore.scrubPhones(detail(block: blocks()['leg1_partner_driver'] as Map<String, dynamic>));
      expect(jsonEncode(out), isNot(contains('09')));
      expect(out['receiver_block']['receiver']['name'], 'Kho Nghi Lộc');
      expect(out['counterpart']['name'], 'Anh Nam');
      expect(out['request']['drop_point']['contact_name'], 'Lê Văn Nam');
    });

    test('lưu chi tiết đơn đang chạy giữ số; đơn đã đóng thì lưu không có số', () async {
      await OfflineStore.saveDetail(account, 'r1', detail(block: blocks()['leg1_xeca_driver'] as Map<String, dynamic>));
      expect(jsonEncode((await OfflineStore.loadDetail(account, 'r1'))!.detail), contains('0901000020'));
      await OfflineStore.saveDetail(account, 'r2', detail(block: blocks()['leg1_xeca_driver'] as Map<String, dynamic>, status: 'completed'));
      expect(jsonEncode((await OfflineStore.loadDetail(account, 'r2'))!.detail), isNot(contains('09')));
    });

    test('đơn vừa vào danh sách "đã xong": xoá số trong chi tiết đã lưu trước đó (kể cả khi sau đó mất mạng)', () async {
      await OfflineStore.saveDetail(account, 'r1', detail(block: blocks()['leg1_partner_driver'] as Map<String, dynamic>));
      expect(await OfflineStore.scrubClosed(account, ['r1', 'khong-co']), 1);
      final cached = (await OfflineStore.loadDetail(account, 'r1'))!.detail;
      expect(jsonEncode(cached), isNot(contains('09')));
      expect(OfflineStore.isClosed(cached), true);
    });
  });

  group('Gói D — thẻ người nhận trên chi tiết', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AppConfig.init(env: Environment.dev);
    });

    Future<void> pump(WidgetTester tester, Map<String, dynamic> j) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReceiverCard(requestId: 'r1', b: ReceiverBlock.fromJson(j)!))));
      await tester.pumpAndSettle();
    }

    testWidgets('hiện người nhận, người giao, nút gọi; thiếu người nhận thì cảnh báo', (tester) async {
      await pump(tester, blocks()['leg1_partner_driver'] as Map<String, dynamic>);
      expect(find.text('Kho trung chuyển nhận hàng'), findsOneWidget);
      expect(find.text('Người nhận: Chị Mai'), findsOneWidget);
      expect(find.text('Người giao tại bến (tài xế XECA)'), findsOneWidget);
      expect(find.byIcon(Icons.call), findsNWidgets(2));
      await pump(tester, blocks()['leg1_missing'] as Map<String, dynamic>);
      expect(find.textContaining('Chưa đủ họ tên và số điện thoại người nhận'), findsOneWidget);
    });

    testWidgets('người nhận đổi sau lần xem trước: băng "Người nhận đã thay đổi", bấm "Đã xem" thì ẩn', (tester) async {
      SharedPreferences.setMockInitialValues({'dev:receiver_seen:r1': '2026-12-04T01:00:00.000Z'});
      await pump(tester, blocks()['leg2_post'] as Map<String, dynamic>);
      expect(find.text('Người nhận đã thay đổi'), findsOneWidget);
      await tester.tap(find.text('Đã xem'));
      await tester.pumpAndSettle();
      expect(find.text('Người nhận đã thay đổi'), findsNothing);
    });

    testWidgets('đơn đóng: không có số, không có nút gọi', (tester) async {
      await pump(tester, blocks()['leg2_closed'] as Map<String, dynamic>);
      expect(find.text('Lê Văn Nam'), findsOneWidget);
      expect(find.byIcon(Icons.call), findsNothing);
    });
  });

  group('Gói J — phần ứng dụng (mục 8.3)', () {
    test('nút bước 7 đổi thành "Báo thiếu hàng", lời nhắc mới', () {
      final s = actionSpecs['report_pickup_diff']!;
      expect([s.title, s.button], ['Báo thiếu hàng tại kho tổng', 'Gửi báo thiếu hàng']);
      expect(s.hint, contains('Lilog nhập lại phần thiếu và in tờ khai mới'));
      expect(actionSpecs['pick_up']!.hint, contains('bấm "Báo thiếu hàng"'));
    });
  });
}
