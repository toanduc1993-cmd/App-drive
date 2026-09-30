import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/models.dart';

RequestDetail detail({List<Map> checkpoints = const []}) => RequestDetail.fromJson({
      'request': {'id': 'r1', 'code': 'KV1-1', 'leg': 1, 'status': 'hn_accepted', 'version': 5},
      'lines': [
        {'id': 'l1', 'product_code': 'GAO25', 'product_name': 'Gạo', 'qty': 40},
        {'id': 'l2', 'product_code': 'DAU', 'product_name': 'Dầu', 'qty': '10.000'},
      ],
      'checkpoints': checkpoints,
      'driver_actions': ['pick_up'],
    });

void main() {
  group('ActionSpec', () {
    test('có cấu hình cho mọi thao tác của tài xế ở 2 chặng', () {
      for (final a in ['schedule', 'accept_hn', 'decline_hn', 'pick_up', 'request_handover', 'receive_handover',
        'refuse_handover', 'start_transit', 'request_stock_in', 'ship', 'deliver', 'complete']) {
        expect(actionSpecs.containsKey(a), isTrue, reason: a);
      }
    });

    test('pick_up: số mặc định = số yêu cầu; thiếu ảnh và tên thủ kho thì báo lỗi', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail();
      final s = initialState(spec, d);
      expect(s.lines['l1']!.qty, 40);
      expect(s.lines['l2']!.qty, 10);
      final errors = validateForm(spec, d, s);
      expect(errors, containsAll(['Thiếu Ảnh hàng', 'Thiếu Ảnh phiếu có chữ ký', 'Nhập tên thủ kho BTCOM xác nhận']));
    });

    test('pick_up: lệch phải có lý do, không vượt số yêu cầu', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail();
      final s = initialState(spec, d)
        ..lines['l1']!.qty = 41
        ..lines['l2']!.qty = 9;
      final errors = validateForm(spec, d, s);
      expect(errors.any((e) => e.startsWith('GAO25: vượt')), isTrue);
      expect(errors.any((e) => e.startsWith('DAU: lệch')), isTrue);
    });

    test('pick_up hợp lệ dựng đúng input gửi server', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail();
      final s = initialState(spec, d)
        ..lines['l2']!.qty = 9
        ..lines['l2']!.reason = 'Thiếu 1 thùng'
        ..keeperName = 'Thủ kho Hà'
        ..photos.addAll(const [Photo('/a.jpg', 'goods'), Photo('/b.jpg', 'receipt')]);
      expect(validateForm(spec, d, s), isEmpty);
      final input = buildInput(spec, d, s);
      expect(input['confirm_method'], 'signature');
      expect(input['confirm_by'], 'Thủ kho Hà');
      expect(input['lines'], [
        {'request_line': 'l1', 'qty': 40},
        {'request_line': 'l2', 'qty': 9, 'reason': 'Thiếu 1 thùng'},
      ]);
      expect((input['photos'] as List).length, 2);
    });

    test('receive_handover lấy số tham chiếu từ mốc b7 và bắt ảnh khi lệch', () {
      final spec = actionSpecs['receive_handover']!;
      final d = detail(checkpoints: [
        {'step': 7, 'action': 'pick_up', 'actor': 'hn', 'lines': [
          {'request_line': 'l1', 'qty': 40}, {'request_line': 'l2', 'qty': 9},
        ]},
      ]);
      final s = initialState(spec, d);
      expect(s.lines['l2']!.qty, 9);
      s.lines['l1']!
        ..qty = 39
        ..reason = 'Móp';
      expect(validateForm(spec, d, s), contains('Có chênh lệch: chụp ít nhất 1 ảnh'));
      s.handoverCode = '12a';
      expect(validateForm(spec, d, s), contains('Mã bàn giao gồm 6 chữ số'));
    });

    test('ship gửi đúng số lệnh (không cho sửa)', () {
      final spec = actionSpecs['ship']!;
      final d = detail();
      final s = initialState(spec, d)..lines['l1']!.qty = 1;
      final lines = buildInput(spec, d, s)['lines'] as List;
      expect(lines.first, {'request_line': 'l1', 'qty': 40});
    });

    test('deliver bắt buộc tên người nhận và toạ độ', () {
      final spec = actionSpecs['deliver']!;
      final d = detail();
      final s = initialState(spec, d);
      expect(validateForm(spec, d, s), containsAll(['Nhập tên người nhận VNPOST', 'Chưa lấy được vị trí — bật GPS và thử lại']));
      s
        ..receiverName = 'Chị Lan'
        ..lat = 18.8
        ..lng = 105.6;
      expect(validateForm(spec, d, s), isEmpty);
      expect(buildInput(spec, d, s)['confirm_by'], 'Chị Lan');
    });

    test('schedule: giờ nhận phải sau hiện tại ít nhất 4 giờ', () {
      final spec = actionSpecs['schedule']!;
      final d = detail();
      final now = DateTime(2026, 10, 1, 8);
      final s = initialState(spec, d)..pickupTime = DateTime(2026, 10, 1, 10);
      expect(validateForm(spec, d, s, now: now), contains('Giờ nhận phải sau hiện tại ít nhất 4 giờ'));
      s.pickupTime = DateTime(2026, 10, 1, 13);
      expect(validateForm(spec, d, s, now: now), isEmpty);
      expect(buildInput(spec, d, s)['pickup_time'], DateTime(2026, 10, 1, 13).toUtc().toIso8601String());
    });

    test('complete cần cả ảnh phiếu có chữ ký và ảnh hàng', () {
      final spec = actionSpecs['complete']!;
      final d = detail();
      final s = initialState(spec, d)..photos.add(const Photo('/x', 'goods'));
      expect(validateForm(spec, d, s), ['Thiếu Ảnh phiếu có chữ ký']);
    });
  });
}
