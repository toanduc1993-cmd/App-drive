import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/services/upgrade_gate.dart';
import 'package:xeca_driver/utils/sha256.dart';

RequestDetail detail({List<Map> checkpoints = const [], List<Map> documents = const [], Map? handover}) => RequestDetail.fromJson({
      'request': {'id': 'r1', 'code': 'KV1-1', 'leg': 1, 'status': 'hn_accepted', 'version': 5},
      'lines': [
        {'id': 'l1', 'product_code': 'GAO25', 'product_name': 'Gạo', 'qty': 40, 'lot': 'A', 'expired_date': '2027-01-01'},
        {'id': 'l2', 'product_code': 'DAU', 'product_name': 'Dầu', 'qty': '10.000'},
      ],
      'checkpoints': checkpoints,
      'documents': documents,
      if (handover != null) 'handover': handover,
      'driver_actions': ['pick_up', 'report_pickup_diff'],
    });
const tokhai = {'kind': 'tokhai', 'no': 'TK-KV1-1', 'status': 'issued', 'step': 7};

void main() {
  group('ActionSpec', () {
    test('có cấu hình cho mọi thao tác của tài xế ở 2 chặng', () {
      for (final a in ['schedule', 'accept_hn', 'decline_hn', 'pick_up', 'report_pickup_diff', 'request_handover',
        'receive_handover', 'confirm_diff_report', 'start_transit', 'request_stock_in', 'receive_px', 'ship', 'deliver',
        'delivery_failed', 'complete']) {
        expect(actionSpecs.containsKey(a), isTrue, reason: a);
      }
    });

    // 1.1.2 "luồng đúng tròn" (22/12/2026): tờ khai điện tử — không còn bắt ảnh tờ khai đã ký, không còn "chờ thủ kho in".
    test('pick_up: số mặc định = số đã xuất; cần tờ khai điện tử và ảnh hàng; KHÔNG cần ảnh tờ khai; không còn tên thủ kho', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail();
      final s = initialState(spec, d);
      expect(s.lines['l1']!.qty, 40);
      expect(s.lines['l2']!.qty, 10);
      final errors = validateForm(spec, d, s);
      expect(errors, containsAll(['Chưa chụp ảnh hàng — bấm "Ảnh hàng" để chụp', 'Kho tổng chưa xuất kho nên chưa có tờ khai — nhờ thủ kho xuất kho rồi mở lại màn này']));
      expect(errors.any((e) => e.contains('Ảnh tờ khai')), isFalse);
      expect(errors.any((e) => e.contains('thủ kho in')), isFalse);
      expect(errors.any((e) => e.contains('thủ kho BTCOM xác nhận')), isFalse);
      expect(spec.requiredPhotoKinds, ['goods']);
    });

    test('pick_up: có tờ khai điện tử, chỉ một ảnh hàng là xác nhận được', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail(documents: [tokhai]);
      final s = initialState(spec, d)..photos.add(const Photo('/a.jpg', 'goods'));
      expect(validateForm(spec, d, s), isEmpty);
      expect((buildInput(spec, d, s)['photos'] as List).length, 1);
    });

    test('pick_up: lệch số thì không xác nhận được — chuyển sang báo chênh lệch', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail(documents: [tokhai]);
      final s = initialState(spec, d)
        ..lines['l2']!.qty = 9
        ..photos.addAll(const [Photo('/a.jpg', 'goods'), Photo('/b.jpg', 'tokhai')]);
      expect(validateForm(spec, d, s), contains('Số nhận khác số kho xuất — bấm "Báo thiếu hàng cho kho"'));
    });

    test('pick_up hợp lệ dựng đúng input gửi server (không confirm_method / confirm_by)', () {
      final spec = actionSpecs['pick_up']!;
      final d = detail(documents: [tokhai]);
      final s = initialState(spec, d)..photos.addAll(const [Photo('/a.jpg', 'goods'), Photo('/b.jpg', 'tokhai')]);
      expect(validateForm(spec, d, s), isEmpty);
      final input = buildInput(spec, d, s);
      expect(input.containsKey('confirm_method'), isFalse);
      expect(input['lines'], [{'request_line': 'l1', 'qty': 40}, {'request_line': 'l2', 'qty': 10}]);
      expect((input['photos'] as List).length, 2);
    });

    test('report_pickup_diff: phải có dòng lệch, lý do và ảnh', () {
      final spec = actionSpecs['report_pickup_diff']!;
      final d = detail(documents: [tokhai]);
      final s = initialState(spec, d);
      expect(validateForm(spec, d, s), containsAll([
        'Chưa có dòng nào thiếu — sửa số ở dòng bị thiếu; nếu đủ hàng thì quay lại và bấm "Xác nhận đã nhận hàng"',
        'Chưa chụp ảnh — bấm "Ảnh hàng hỏng / thiếu" để chụp ít nhất 1 tấm',
      ]));
      s.lines['l1']!.qty = 38;
      expect(validateForm(spec, d, s), contains('Dòng Gạo: nhận 38, kho xuất 40 — chọn lý do thiếu'));
      s
        ..lines['l1']!.reason = 'Thiếu 2 bao'
        ..photos.add(const Photo('/c.jpg', 'damage'));
      expect(validateForm(spec, d, s), isEmpty);
    });

    test('receive_handover: mã bàn giao bắt buộc, kiểm bằng bản băm khi ngoại tuyến', () {
      final spec = actionSpecs['receive_handover']!;
      final d = detail(handover: {'hash': sha256Hex('123456|r1')});
      final s = initialState(spec, d)..photos.add(const Photo('/g.jpg', 'goods'));
      expect(validateForm(spec, d, s), contains('Chưa nhập mã bàn giao — nhờ tài xế XECA đọc mã 6 số'));
      s.handoverCode = '654321';
      expect(validateForm(spec, d, s), contains('Mã bàn giao chưa đúng — hỏi lại tài xế XECA rồi nhập lại'));
      s.handoverCode = '123456';
      expect(validateForm(spec, d, s), isEmpty);
      expect(buildInput(spec, d, s)['handover_code'], '123456');
    });

    test('confirm_diff_report và receive_px cần chứng từ đúng trạng thái', () {
      final d = detail(documents: [{'kind': 'bbcl', 'no': 'BBCL-1', 'status': 'pending', 'step': 9}]);
      expect(validateForm(actionSpecs['confirm_diff_report']!, d, ActionFormState()), isEmpty);
      expect(validateForm(actionSpecs['confirm_diff_report']!, detail(), ActionFormState()),
          ['Không còn biên bản nào chờ xác nhận — bấm mũi tên quay lại']);
      expect(validateForm(actionSpecs['receive_px']!, detail(), ActionFormState()), ['Kho chưa in phiếu xuất kho — nhờ nhân viên kho in phiếu rồi mở lại màn này']);
      final px = detail(documents: [{'kind': 'px', 'no': 'PX-1', 'status': 'printed', 'step': 17}]);
      expect(validateForm(actionSpecs['receive_px']!, px, ActionFormState()), isEmpty);
    });

    test('delivery_failed cần lý do, ảnh hiện trường và toạ độ', () {
      final spec = actionSpecs['delivery_failed']!;
      final d = detail();
      final s = initialState(spec, d);
      expect(validateForm(spec, d, s), containsAll([
        'Chưa chọn lý do — bấm một lý do ở trên',
        'Chưa chụp ảnh hiện trường — bấm "Ảnh hiện trường" để chụp',
        'Máy chưa lấy được vị trí — bật Định vị trên điện thoại rồi bấm lại nút',
      ]));
    });

    test('deliver gửi "bên nhận không ký" khi đánh dấu; schedule gửi chuyến xe', () {
      final deliver = actionSpecs['deliver']!;
      final d = detail();
      final s = initialState(deliver, d)
        ..receiverName = 'Chị Lan'
        ..noSignature = true;
      expect(buildInput(deliver, d, s)['no_signature'], isTrue);
      final schedule = actionSpecs['schedule']!;
      final s2 = initialState(schedule, d)..busTrip = ' Xe 29B-123 07:30 ';
      expect(buildInput(schedule, d, s2)['bus_trip'], 'Xe 29B-123 07:30');
    });

    test('tối đa 10 ảnh mỗi thao tác', () {
      final spec = actionSpecs['complete']!;
      final d = detail();
      final s = initialState(spec, d)..photos.addAll([for (var i = 0; i < 11; i++) Photo('/p$i', i == 0 ? 'receipt' : 'goods')]);
      expect(validateForm(spec, d, s), contains('Đang có 11 ảnh, chỉ được 10 — bấm dấu × trên ảnh để xoá bớt'));
    });

    test('ảnh gửi kèm thời điểm chụp và toạ độ', () {
      final p = Photo('/a.jpg', 'goods', takenAt: DateTime.utc(2026, 10, 28, 1, 2, 3), lat: 21.0, lng: 105.8);
      expect(p.toJson(), {'url': '/a.jpg', 'kind': 'goods', 'taken_at': '2026-10-28T01:02:03.000Z', 'lat': 21.0, 'lng': 105.8});
    });

    test('sha256 khớp vector chuẩn và cách máy chủ băm mã bàn giao', () {
      expect(sha256Hex(''), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256Hex('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(sha256Hex('a' * 1000).length, 64);
    });

    test('so phiên bản app với bản tối thiểu', () {
      expect(versionLess('1.0.9', '1.1.0'), isTrue);
      expect(versionLess('1.10.0', '1.9.3'), isFalse);
      expect(versionLess('1.1', '1.1.0'), isFalse);
      expect(versionLess('1.1.0', '1.1.0'), isFalse);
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
      expect(validateForm(spec, d, s), contains('Có dòng thiếu / lệch — bấm "Ảnh hàng hỏng / thiếu" để chụp ít nhất 1 tấm'));
      s.handoverCode = '12a';
      expect(validateForm(spec, d, s), contains('Mã bàn giao phải đủ 6 số — hỏi lại tài xế XECA'));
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
      expect(validateForm(spec, d, s), containsAll([
        'Chưa ghi tên người nhận — hỏi tên nhân viên bưu điện rồi gõ vào ô',
        'Máy chưa lấy được vị trí — bật Định vị trên điện thoại rồi bấm lại nút',
      ]));
      s
        ..receiverName = 'Chị Lan'
        ..lat = 18.8
        ..lng = 105.6;
      // Đợt B: ứng dụng không chọn sẵn "Nhận đủ" hộ tài xế.
      expect(s.goodsChoice, isNull);
      expect(validateForm(spec, d, s), ['Chưa chọn — bấm "Nhận đủ" hoặc "Nhận thiếu"']);
      s.goodsChoice = 'ok';
      expect(validateForm(spec, d, s), isEmpty);
      expect(buildInput(spec, d, s)['confirm_by'], 'Chị Lan');
    });

    // 20/12/2026 (anh Toàn): bỏ điều kiện "sau hiện tại ít nhất 4 giờ" — chỉ bắt buộc chọn ngày giờ.
    test('schedule: chỉ bắt buộc chọn ngày giờ, giờ nhận ngay sau hiện tại hay đã qua vẫn hợp lệ', () {
      final spec = actionSpecs['schedule']!;
      final d = detail();
      final s = initialState(spec, d);
      expect(validateForm(spec, d, s), ['Chưa chọn ngày giờ nhận hàng — bấm dòng "Chọn ngày giờ nhận tại bến"']);
      s.pickupTime = DateTime.now().add(const Duration(minutes: 1));
      expect(validateForm(spec, d, s), isEmpty);
      s.pickupTime = DateTime.now().subtract(const Duration(days: 2));
      expect(validateForm(spec, d, s), isEmpty);
      s.pickupTime = DateTime(2026, 10, 1, 13);
      expect(buildInput(spec, d, s)['pickup_time'], DateTime(2026, 10, 1, 13).toUtc().toIso8601String());
      expect(spec.hint, isNot(contains('4 giờ')));
    });

    test('schedule: ô chọn ngày từ 7 ngày trước tới 60 ngày sau, gợi ý ngày mong muốn, không cộng giờ', () {
      final now = DateTime(2026, 12, 20, 9, 15);
      final r = pickupPickerRange(now, requestedDate: '2026-12-22');
      expect(r.first, DateTime(2026, 12, 13));
      expect(r.last, DateTime(2027, 2, 18, 23, 59));
      expect(r.initial, DateTime(2026, 12, 22, 9, 15));
      expect(pickupPickerRange(now).initial, now, reason: 'không có ngày mong muốn: hiện tại, không cộng 5 giờ');
      expect(pickupPickerRange(now, requestedDate: '2026-12-15').initial, now, reason: 'ngày yêu cầu đã qua: gợi ý hôm nay (1.3.0+21)');
      expect(pickupPickerRange(now, requestedDate: '2026-12-20').initial, now, reason: 'ngày yêu cầu là hôm nay: giữ');
      final picked = DateTime(2026, 12, 21, 14, 0);
      expect(pickupPickerRange(now, picked: picked, requestedDate: '2026-12-22').initial, picked, reason: 'đã chọn thì giữ');
      expect(pickupPickerRange(now, requestedDate: '2026-11-01').initial, now, reason: 'ngày yêu cầu đã qua lâu: cũng là hôm nay');
      expect(r.first, DateTime(2026, 12, 13), reason: 'vẫn chọn tay được ngày đã qua trong 7 ngày');
      expect(pickupPickerRange(now, requestedDate: '2027-06-01').initial, DateTime(2027, 2, 18, 9, 15));
      expect(pickupPickerRange(now, requestedDate: 'sai').initial, now);
    });

    test('complete cần cả ảnh phiếu có chữ ký và ảnh hàng', () {
      final spec = actionSpecs['complete']!;
      final d = detail();
      final s = initialState(spec, d)..photos.add(const Photo('/x', 'goods'));
      expect(validateForm(spec, d, s), ['Chưa chụp ảnh phiếu có chữ ký — bấm "Ảnh phiếu có chữ ký" để chụp']);
    });
  });
}
