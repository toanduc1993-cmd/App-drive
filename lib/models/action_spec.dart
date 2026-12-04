import 'dart:math';

import '../utils/sha256.dart';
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
  final Need gps;
  final bool confirmOnly;
  final bool danger;
  /// b4: chuyến xe khách (tuỳ chọn, ≤ 50 ký tự).
  final bool busTrip;
  /// b7 pick_up: số thực nhận phải bằng số đã xuất — thiếu thì dùng "Báo thiếu hàng" (YCBS-01 §5.3; YCBS-03 Gói J mục 8.3).
  final bool noDiff;
  /// b7 report_pickup_diff: phải có ít nhất một dòng lệch.
  final bool requireDiff;
  /// Phải có ít nhất một ảnh (bất kỳ loại).
  final bool requirePhoto;
  /// b18 deliver: ô "Bên nhận không ký".
  final bool noSignature;
  /// Chứng từ phải có trước khi làm: 'tokhai' (b7), 'px' (b17), 'bbcl9' (b9 xác nhận biên bản).
  final String? needsDoc;

  const ActionSpec({
    required this.name, required this.step, required this.title, required this.button, this.hint,
    this.lineMode = LineMode.none, this.refStep, this.photoOnDiff = false, this.requiredPhotoKinds = const [],
    this.allowPhotos = false, this.reason = Need.none, this.pickupTime = false, this.keeper = false,
    this.handoverCode = false, this.receiverName = false, this.gps = Need.optional,
    this.confirmOnly = false,
    this.danger = false, this.busTrip = false, this.noDiff = false, this.requireDiff = false, this.requirePhoto = false,
    this.noSignature = false, this.needsDoc,
  });
}

const actionSpecs = <String, ActionSpec>{
  'schedule': ActionSpec(name: 'schedule', step: 4, title: 'Chốt lịch nhận hàng tại bến', button: 'Chốt lịch',
      hint: 'Chọn giờ có mặt tại điểm bàn giao ở bến (sau thời điểm chốt ít nhất 4 giờ) và chuyến xe khách nếu đã biết.',
      pickupTime: true, busTrip: true, reason: Need.optional),
  'accept_hn': ActionSpec(name: 'accept_hn', step: 6, title: 'Nhận việc', button: 'Nhận việc', confirmOnly: true),
  'decline_hn': ActionSpec(name: 'decline_hn', step: 6, title: 'Từ chối việc', button: 'Từ chối',
      reason: Need.required, danger: true),
  // b7 (YCBS-01 §5.3): thủ kho xuất kho trên Lilog và in tờ khai trước; tài xế xác nhận sau cùng, số phải khớp số đã xuất.
  'pick_up': ActionSpec(name: 'pick_up', step: 7, title: 'Nhận hàng tại kho tổng', button: 'Xác nhận đã nhận hàng',
      hint: 'Đếm từng lô cùng thủ kho BTCOM. Đối chiếu số tờ khai trên màn hình với tờ khai giấy. '
          'Chụp hàng đã lên xe và tờ khai đã ký. Thiếu hàng: bấm "Báo thiếu hàng", không xác nhận.',
      lineMode: LineMode.editable, allowPhotos: true, requiredPhotoKinds: ['goods', 'tokhai'], noDiff: true, needsDoc: 'tokhai'),
  // YCBS-03 Gói J (mục 8.3, phần ứng dụng — đợt 3): đổi tên "Báo chênh lệch" thành "Báo thiếu hàng" và lời nhắc mới. Cùng hành động
  // report_pickup_diff, máy chủ quyết định gửi sự kiện báo thiếu sang Lilog hay để thủ kho làm tay.
  'report_pickup_diff': ActionSpec(name: 'report_pickup_diff', step: 7, title: 'Báo thiếu hàng tại kho tổng',
      button: 'Gửi báo thiếu hàng',
      hint: 'Ghi số thực nhận từng lô (ít hơn số đã xuất) và lý do, chụp ảnh. Lilog nhập lại phần thiếu và in tờ khai mới; '
          'chờ tờ khai mới rồi xác nhận nhận hàng. Nhận nhiều hơn số đã xuất: báo thủ kho xử lý.',
      lineMode: LineMode.editable, allowPhotos: true, requireDiff: true, requirePhoto: true),
  'request_handover': ActionSpec(name: 'request_handover', step: 8, title: 'Yêu cầu bàn giao tại bến',
      button: 'Gửi yêu cầu bàn giao', reason: Need.optional,
      hint: 'Cần ở gần điểm bàn giao của đối tác tại bến; ngoài phạm vi phải ghi lý do. Đọc mã bàn giao cho tài xế đối tác.'),
  'receive_handover': ActionSpec(name: 'receive_handover', step: 9, title: 'Nhận hàng tại bến', button: 'Xác nhận nhận hàng',
      hint: 'Đối chiếu số tờ khai trên màn hình với tờ khai giấy, ký liên 2. Đếm từng lô; lệch thì ghi lý do và chụp ảnh — '
          'hệ thống lập biên bản chênh lệch để tài xế XECA xác nhận.',
      lineMode: LineMode.editable, refStep: 7, photoOnDiff: true, allowPhotos: true, requiredPhotoKinds: ['goods'],
      handoverCode: true),
  'confirm_diff_report': ActionSpec(name: 'confirm_diff_report', step: 9, title: 'Xác nhận biên bản chênh lệch tại bến',
      button: 'Xác nhận biên bản', confirmOnly: true, needsDoc: 'bbcl9',
      hint: 'Tài xế đối tác ghi nhận số khác số bạn đã nhận tại kho tổng. Kiểm lại cùng tài xế đối tác rồi xác nhận.'),
  'refuse_handover': ActionSpec(name: 'refuse_handover', step: 9, title: 'Từ chối nhận tại bến', button: 'Từ chối nhận',
      reason: Need.required, allowPhotos: true, requiredPhotoKinds: ['damage'], danger: true),
  'start_transit': ActionSpec(name: 'start_transit', step: 10, title: 'Bắt đầu vận chuyển về kho', button: 'Bắt đầu',
      confirmOnly: true),
  'request_stock_in': ActionSpec(name: 'request_stock_in', step: 11, title: 'Yêu cầu nhập kho trung chuyển',
      button: 'Gửi yêu cầu nhập kho', reason: Need.optional,
      hint: 'Cần ở gần kho trung chuyển; ngoài phạm vi phải ghi lý do.'),
  'receive_px': ActionSpec(name: 'receive_px', step: 17, title: 'Nhận phiếu xuất kho 03 liên', button: 'Đã nhận phiếu',
      confirmOnly: true, needsDoc: 'px',
      hint: 'Nhận đủ 03 liên phiếu xuất kho do vận hành kho in, đối chiếu số phiếu trên màn hình.'),
  'ship': ActionSpec(name: 'ship', step: 17, title: 'Nhận hàng xuất kho', button: 'Xác nhận xuất kho',
      hint: 'Đối chiếu đúng lô, đúng số. Lệch thì KHÔNG xác nhận — báo vận hành kho gửi đề xuất đổi lô.',
      lineMode: LineMode.exact),
  'deliver': ActionSpec(name: 'deliver', step: 18, title: 'Giao cho bưu điện', button: 'Xác nhận đã giao',
      hint: 'Kiểm đếm cùng nhân viên VNPOST, ghi số thực giao và tên người nhận. Lệch thì ghi lý do và chụp ảnh.',
      lineMode: LineMode.editable, refStep: 17, receiverName: true, gps: Need.required, photoOnDiff: true, allowPhotos: true,
      noSignature: true),
  'delivery_failed': ActionSpec(name: 'delivery_failed', step: 18, title: 'Không giao được', button: 'Báo không giao được',
      hint: 'Bưu điện đóng cửa / không có người nhận: chụp ảnh tại chỗ. Đơn giữ "đang giao" để giao lại.',
      reason: Need.required, allowPhotos: true, requiredPhotoKinds: ['other'], gps: Need.required, danger: true),
  'complete': ActionSpec(name: 'complete', step: 19, title: 'Hoàn tất giao', button: 'Hoàn tất',
      hint: 'Chụp 03 liên phiếu xuất kho đã ký (rõ chữ ký, tên) và ảnh hàng tại điểm giao.',
      allowPhotos: true, requiredPhotoKinds: ['receipt', 'goods']),
};

const photoKindLabel = {
  'goods': 'Ảnh hàng', 'receipt': 'Ảnh phiếu có chữ ký', 'tokhai': 'Ảnh tờ khai đã ký', 'damage': 'Ảnh hư hỏng/lệch',
  'other': 'Ảnh hiện trường',
};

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
  String busTrip = '';
  bool noSignature = false;
  double? lat;
  double? lng;
  /// b8: mã bàn giao hiển thị cho tài xế XECA — máy chủ dẫn xuất từ số tờ khai (T4) nên hiện được khi ngoại tuyến.
  /// [generatedHandoverCode]: chỉ khi máy chủ chưa có mã (môi trường thử chưa cấu hình khoá) — app sinh và gửi lên.
  String? shownHandoverCode;
  String? generatedHandoverCode;
  /// YCBS-03 Gói C: số kiện thực nhận / thực giao (null = chưa nhập).
  int? packsReceived;
}

/// YCBS-03 Gói C: cách nhập số kiện của thao tác — máy chủ quyết định (detail.packs.modes); null = không có ô số kiện.
String? packsMode(ActionSpec spec, RequestDetail d) => d.packs?.modeFor(spec.name);

/// Xác nhận nhanh theo kiện và số nhập khác số phải nhận (đã biết số phải nhận).
bool packsMismatch(ActionSpec spec, RequestDetail d, ActionFormState s) {
  final exp = d.packs?.expected;
  return packsMode(spec, d) == 'quick' && exp != null && s.packsReceived != null && s.packsReceived != exp;
}

/// Có hiện bảng số từng dòng không: xác nhận nhanh khớp kiện thì ẩn (hệ thống tự ghi số từng dòng).
bool showLines(ActionSpec spec, RequestDetail d, ActionFormState s) {
  if (spec.lineMode == LineMode.none) return false;
  if (packsMode(spec, d) != 'quick') return true;
  return d.packs?.expected == null || s.packsReceived == null || packsMismatch(spec, d, s);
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
  if (spec.name == 'request_handover') {
    if ((d.handoverCode ?? '').isNotEmpty) {
      s.shownHandoverCode = d.handoverCode;
    } else {
      s.generatedHandoverCode = s.shownHandoverCode = newHandoverCode();
    }
  }
  if (spec.lineMode != LineMode.none) {
    referenceQty(spec, d).forEach((id, q) => s.lines[id] = LineEntry(q));
  }
  return s;
}

/// b9 khi ngoại tuyến: so mã nhập với bản băm máy chủ gửi (T4). Không có bản băm (chưa có tờ khai) thì để máy chủ kiểm.
bool handoverCodeMatches(RequestDetail d, String code) =>
    d.handoverHash == null || sha256Hex('$code|${d.job.id}') == d.handoverHash;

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
      if (e.value.qty != r && e.value.reason.trim().isEmpty && !spec.noDiff) errors.add('$name: lệch so với ${_fmt(r)}, nhập lý do');
    }
  }
  if (spec.noDiff && hasDiff(spec, d, s)) errors.add('Số thực nhận khác số đã xuất — bấm "Báo thiếu hàng" để thủ kho điều chỉnh');
  if (spec.requireDiff && !hasDiff(spec, d, s)) errors.add('Không có dòng nào lệch số đã xuất');
  if (spec.requirePhoto && s.photos.isEmpty) errors.add('Chụp ít nhất 1 ảnh');
  if (s.photos.length > 10) errors.add('Tối đa 10 ảnh mỗi thao tác');
  if (spec.needsDoc != null) {
    final missing = switch (spec.needsDoc) {
      'tokhai' => d.doc('tokhai')?.status != 'issued' ? 'Chưa có tờ khai — chờ thủ kho in tờ khai trên Lilog' : null,
      'px' => d.doc('px')?.status != 'printed' ? 'Vận hành kho chưa in phiếu xuất kho' : null,
      'bbcl9' => d.doc('bbcl', step: 9)?.status != 'pending' ? 'Không có biên bản chênh lệch chờ xác nhận' : null,
      _ => null,
    };
    if (missing != null) errors.add(missing);
  }
  if (spec.busTrip && s.busTrip.trim().length > 50) errors.add('Chuyến xe tối đa 50 ký tự');
  for (final kind in spec.requiredPhotoKinds) {
    if (!s.photos.any((p) => p.kind == kind)) errors.add('Thiếu ${photoKindLabel[kind] ?? kind}');
  }
  if (spec.photoOnDiff && hasDiff(spec, d, s) && s.photos.isEmpty) errors.add('Có chênh lệch: chụp ít nhất 1 ảnh');
  if (spec.keeper && s.keeperName.trim().isEmpty) errors.add('Nhập tên thủ kho BTCOM xác nhận');
  if (spec.handoverCode) {
    // Bắt buộc ở b9, kể cả khi hai bên cùng ngoại tuyến (YCBS-01 §5.4).
    if (!RegExp(r'^\d{6}$').hasMatch(s.handoverCode)) {
      errors.add('Nhập mã bàn giao 6 chữ số do tài xế XECA đọc');
    } else if (!handoverCodeMatches(d, s.handoverCode)) {
      errors.add('Mã bàn giao không đúng');
    }
  }
  if (spec.receiverName && s.receiverName.trim().isEmpty) errors.add('Nhập tên người nhận VNPOST');
  // YCBS-03 Gói C: số kiện (máy chủ kiểm lại).
  final mode = packsMode(spec, d);
  if (mode == 'quick' && d.packs?.expected != null) {
    final exp = d.packs?.expected;
    if (s.packsReceived == null) {
      errors.add('Nhập số kiện thực nhận');
    } else if (s.packsReceived! < 0) {
      errors.add('Số kiện không hợp lệ');
    } else if (packsMismatch(spec, d, s)) {
      if (spec.name == 'pick_up') {
        errors.add('Số kiện thực nhận ${s.packsReceived} khác tổng số kiện thực giao $exp — bấm "Báo thiếu hàng" để thủ kho điều chỉnh');
      } else {
        if (s.reason.trim().isEmpty) errors.add('Số kiện lệch (${s.packsReceived}/$exp): nhập lý do');
        if (s.photos.isEmpty) errors.add('Số kiện lệch (${s.packsReceived}/$exp): chụp ít nhất 1 ảnh');
      }
    }
  } else if (mode != null && s.packsReceived != null && s.packsReceived! < 0) {
    errors.add('Số kiện không hợp lệ');
  }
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
  if (spec.noSignature && s.noSignature) input['no_signature'] = true;
  if (spec.busTrip && s.busTrip.trim().isNotEmpty) input['bus_trip'] = s.busTrip.trim();
  if (spec.handoverCode && s.handoverCode.isNotEmpty) input['handover_code'] = s.handoverCode;
  if (s.generatedHandoverCode != null) input['handover_code'] = s.generatedHandoverCode;
  // YCBS-03 Gói C: số kiện chỉ gửi khi máy chủ có cách nhập cho thao tác này (máy chủ cũ / chưa bật: không gửi).
  if (packsMode(spec, d) != null && s.packsReceived != null) input['packs_received'] = s.packsReceived;
  return input;
}

String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
