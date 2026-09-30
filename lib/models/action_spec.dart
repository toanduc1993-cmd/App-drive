import 'dart:math';

import 'models.dart';

/// Cách nhập số lượng theo dòng.
enum LineMode {
  none,
  /// Sửa được, mặc định = số tham chiếu, không vượt tham chiếu; lệch cần lý do.
  editable,
  /// Chỉ hiển thị để đối chiếu — gửi đúng số tham chiếu (b17: lô đã được BTCOM giữ đúng số).
  exact,
}

enum Need { none, optional, required }

/// Cấu hình form cho 1 thao tác của tài xế (SPEC app tài xế §4.4). Server vẫn kiểm lại mọi điều kiện —
/// kiểm tra ở app chỉ để báo sớm, đỡ gửi đi rồi mới bị từ chối.
class ActionSpec {
  final String name;
  final int step;
  final String title;
  final String button;
  final String? hint;
  final LineMode lineMode;
  /// Mốc lấy số tham chiếu (null = số yêu cầu gốc).
  final int? refStep;
  final bool photoOnDiff;
  final List<String> requiredPhotoKinds;
  final bool allowPhotos;
  final Need reason;
  final bool pickupTime;
  final bool keeper;
  final bool handoverCode;
  final bool receiverName;
  /// b9: biển số xe khách in trên tờ khai gửi hàng (SPEC XECA §6.4), không bắt buộc.
  final bool vehiclePlate;
  final Need gps;
  final bool confirmOnly;
  final bool danger;

  const ActionSpec({
    required this.name, required this.step, required this.title, required this.button, this.hint,
    this.lineMode = LineMode.none, this.refStep, this.photoOnDiff = false, this.requiredPhotoKinds = const [],
    this.allowPhotos = false, this.reason = Need.none, this.pickupTime = false, this.keeper = false,
    this.handoverCode = false, this.receiverName = false, this.vehiclePlate = false, this.gps = Need.optional,
    this.confirmOnly = false,
    this.danger = false,
  });
}

const actionSpecs = <String, ActionSpec>{
  'schedule': ActionSpec(name: 'schedule', step: 4, title: 'Chốt lịch nhận hàng tại bến', button: 'Chốt lịch',
      hint: 'Chọn giờ có mặt tại văn phòng Sao Nghệ ở bến Nước Ngầm (sau hiện tại ít nhất 4 giờ).',
      pickupTime: true, reason: Need.optional),
  'accept_hn': ActionSpec(name: 'accept_hn', step: 6, title: 'Nhận việc', button: 'Nhận việc', confirmOnly: true),
  'decline_hn': ActionSpec(name: 'decline_hn', step: 6, title: 'Từ chối việc', button: 'Từ chối',
      reason: Need.required, danger: true),
  'pick_up': ActionSpec(name: 'pick_up', step: 7, title: 'Nhận hàng tại kho tổng', button: 'Xác nhận đã nhận hàng',
      hint: 'Đếm hàng cùng thủ kho BTCOM. Chụp lô hàng đã lên xe và phiếu xuất có chữ ký thủ kho.',
      lineMode: LineMode.editable, allowPhotos: true, requiredPhotoKinds: ['goods', 'receipt'], keeper: true),
  'request_handover': ActionSpec(name: 'request_handover', step: 8, title: 'Yêu cầu bàn giao tại bến',
      button: 'Gửi yêu cầu bàn giao', reason: Need.optional,
      hint: 'Cần ở trong 500 m quanh văn phòng Sao Nghệ tại bến; ngoài phạm vi phải ghi lý do.'),
  'receive_handover': ActionSpec(name: 'receive_handover', step: 9, title: 'Nhận hàng tại bến', button: 'Xác nhận nhận hàng',
      hint: 'Đối chiếu từng dòng với số tài xế XECA đã nhận. Lệch/hỏng: ghi lý do và chụp ảnh.',
      lineMode: LineMode.editable, refStep: 7, photoOnDiff: true, allowPhotos: true, handoverCode: true, vehiclePlate: true),
  'refuse_handover': ActionSpec(name: 'refuse_handover', step: 9, title: 'Từ chối nhận tại bến', button: 'Từ chối nhận',
      reason: Need.required, allowPhotos: true, requiredPhotoKinds: ['damage'], danger: true),
  'start_transit': ActionSpec(name: 'start_transit', step: 10, title: 'Bắt đầu vận chuyển về kho', button: 'Bắt đầu',
      confirmOnly: true),
  'request_stock_in': ActionSpec(name: 'request_stock_in', step: 11, title: 'Yêu cầu nhập kho Sao Nghệ',
      button: 'Gửi yêu cầu nhập kho', reason: Need.optional,
      hint: 'Cần ở trong 500 m quanh kho Nghi Lộc; ngoài phạm vi phải ghi lý do.'),
  'ship': ActionSpec(name: 'ship', step: 17, title: 'Nhận hàng xuất kho', button: 'Xác nhận xuất kho',
      hint: 'Đối chiếu đúng lô, đúng số. Lệch thì KHÔNG xác nhận — báo vận hành kho gửi đề xuất đổi lô.',
      lineMode: LineMode.exact),
  'deliver': ActionSpec(name: 'deliver', step: 18, title: 'Giao cho bưu điện', button: 'Xác nhận đã giao',
      hint: 'Kiểm đếm cùng nhân viên VNPOST, ghi số thực giao và tên người nhận.',
      lineMode: LineMode.editable, refStep: 17, receiverName: true, gps: Need.required),
  'complete': ActionSpec(name: 'complete', step: 19, title: 'Hoàn tất giao', button: 'Hoàn tất',
      hint: 'Chụp phiếu giao đã ký (rõ chữ ký, tên) và ảnh hàng tại điểm giao.',
      allowPhotos: true, requiredPhotoKinds: ['receipt', 'goods']),
};

const photoKindLabel = {'goods': 'Ảnh hàng', 'receipt': 'Ảnh phiếu có chữ ký', 'damage': 'Ảnh hư hỏng/lệch', 'other': 'Ảnh khác'};

/// Số nhập cho 1 dòng.
class LineEntry {
  num qty;
  String reason;
  LineEntry(this.qty, [this.reason = '']);
}

/// Trạng thái form (UI giữ, hàm thuần kiểm tra/dựng input).
class ActionFormState {
  DateTime? pickupTime;
  String reason = '';
  final Map<String, LineEntry> lines = {};
  final List<Photo> photos = [];
  String keeperName = '';
  String handoverCode = '';
  String receiverName = '';
  String vehiclePlate = '';
  double? lat;
  double? lng;
  /// b8: mã bàn giao 6 số do app sinh — hiện được cả khi ngoại tuyến (SPEC XECA §6.3).
  String? generatedHandoverCode;
}

final _rng = Random.secure();
String newHandoverCode() => _rng.nextInt(1000000).toString().padLeft(6, '0');

/// Số tham chiếu của từng dòng: số ở mốc [spec.refStep] nếu có, không thì số yêu cầu.
Map<String, num> referenceQty(ActionSpec spec, RequestDetail d) {
  final at = spec.refStep == null ? const <String, num>{} : d.qtyAtStep(spec.refStep!);
  return {for (final l in d.lines) l.id: at[l.id] ?? l.qty};
}

/// Khởi tạo form: số mặc định = số tham chiếu.
ActionFormState initialState(ActionSpec spec, RequestDetail d) {
  final s = ActionFormState();
  if (spec.name == 'request_handover') s.generatedHandoverCode = newHandoverCode();
  if (spec.lineMode != LineMode.none) {
    referenceQty(spec, d).forEach((id, q) => s.lines[id] = LineEntry(q));
  }
  return s;
}

bool hasDiff(ActionSpec spec, RequestDetail d, ActionFormState s) {
  final ref = referenceQty(spec, d);
  return s.lines.entries.any((e) => e.value.qty != ref[e.key]);
}

/// Kiểm tra phía app. Trả danh sách lỗi (rỗng = hợp lệ).
List<String> validateForm(ActionSpec spec, RequestDetail d, ActionFormState s, {DateTime? now}) {
  final errors = <String>[];
  final ref = referenceQty(spec, d);
  final byId = {for (final l in d.lines) l.id: l};
  if (spec.pickupTime) {
    if (s.pickupTime == null) {
      errors.add('Chọn ngày giờ nhận hàng tại bến');
    } else if (s.pickupTime!.isBefore((now ?? DateTime.now()).add(const Duration(hours: 4)))) {
      errors.add('Giờ nhận phải sau hiện tại ít nhất 4 giờ');
    }
  }
  if (spec.reason == Need.required && s.reason.trim().isEmpty) errors.add('Nhập lý do');
  if (spec.lineMode == LineMode.editable) {
    for (final e in s.lines.entries) {
      final r = ref[e.key] ?? 0;
      final name = byId[e.key]?.productCode ?? e.key;
      if (e.value.qty < 0) errors.add('$name: số lượng không hợp lệ');
      if (e.value.qty > r) errors.add('$name: vượt số tham chiếu ${_fmt(r)}');
      if (e.value.qty != r && e.value.reason.trim().isEmpty) errors.add('$name: lệch so với ${_fmt(r)}, nhập lý do');
    }
  }
  for (final kind in spec.requiredPhotoKinds) {
    if (!s.photos.any((p) => p.kind == kind)) errors.add('Thiếu ${photoKindLabel[kind] ?? kind}');
  }
  if (spec.photoOnDiff && hasDiff(spec, d, s) && s.photos.isEmpty) errors.add('Có chênh lệch: chụp ít nhất 1 ảnh');
  if (spec.keeper && s.keeperName.trim().isEmpty) errors.add('Nhập tên thủ kho BTCOM xác nhận');
  if (spec.handoverCode && s.handoverCode.isNotEmpty && !RegExp(r'^\d{6}$').hasMatch(s.handoverCode)) {
    errors.add('Mã bàn giao gồm 6 chữ số');
  }
  if (spec.receiverName && s.receiverName.trim().isEmpty) errors.add('Nhập tên người nhận VNPOST');
  if (spec.gps == Need.required && (s.lat == null || s.lng == null)) errors.add('Chưa lấy được vị trí — bật GPS và thử lại');
  return errors;
}

/// Dựng `input` gửi `kv.request.act` (SPEC XECA §4.2).
Map<String, dynamic> buildInput(ActionSpec spec, RequestDetail d, ActionFormState s) {
  final input = <String, dynamic>{};
  if (s.reason.trim().isNotEmpty) input['reason'] = s.reason.trim();
  if (spec.pickupTime && s.pickupTime != null) input['pickup_time'] = s.pickupTime!.toUtc().toIso8601String();
  if (spec.lineMode != LineMode.none) {
    final ref = referenceQty(spec, d);
    input['lines'] = [
      for (final l in d.lines)
        {
          'request_line': l.id,
          'qty': spec.lineMode == LineMode.exact ? ref[l.id] : s.lines[l.id]?.qty ?? ref[l.id],
          if ((s.lines[l.id]?.reason ?? '').trim().isNotEmpty && spec.lineMode == LineMode.editable)
            'reason': s.lines[l.id]!.reason.trim(),
        }
    ];
  }
  // Ảnh chưa tải lên (ngoại tuyến) đi theo hàng đợi, tải lên khi đồng bộ — không gửi trong input.
  final uploaded = s.photos.where((p) => !p.isLocal).toList();
  if (uploaded.isNotEmpty) input['photos'] = uploaded.map((p) => p.toJson()).toList();
  if (spec.keeper) {
    input['confirm_method'] = 'signature';
    input['confirm_by'] = s.keeperName.trim();
  }
  if (spec.receiverName) input['confirm_by'] = s.receiverName.trim();
  if (spec.handoverCode && s.handoverCode.isNotEmpty) input['handover_code'] = s.handoverCode;
  if (s.generatedHandoverCode != null) input['handover_code'] = s.generatedHandoverCode;
  if (spec.vehiclePlate && s.vehiclePlate.trim().isNotEmpty) input['vehicle_plate'] = s.vehiclePlate.trim().toUpperCase();
  return input;
}

String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
