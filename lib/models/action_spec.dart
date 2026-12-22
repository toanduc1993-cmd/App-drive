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
  /// b7 pick_up: số thực nhận phải bằng số đã xuất — lệch thì dùng "Báo chênh lệch" (YCBS-01 §5.3).
  final bool noDiff;
  /// b7 report_pickup_diff: phải có ít nhất một dòng lệch.
  final bool requireDiff;
  /// Phải có ít nhất một ảnh (bất kỳ loại).
  final bool requirePhoto;
  /// b18 deliver: ô "Bên nhận không ký".
  final bool noSignature;
  /// Chứng từ phải có trước khi làm: 'tokhai' (b7), 'px' (b17), 'bbcl9' (b9 xác nhận biên bản).
  final String? needsDoc;
  /// Nơi phải ở gần khi gửi (b8: 'station' = điểm bàn giao tại bến; b11: 'warehouse' = kho trung chuyển). Ngoài bán kính thì
  /// phải ghi lý do — ứng dụng tự tính trước khi gửi (1.1.2+10) nếu máy chủ gửi toạ độ ([RequestDetail.geo]).
  final String? geoTarget;
  /// Có nút "Đủ hàng, đúng số" ở đầu danh sách dòng (b7, b9, b18).
  final bool quickAll;

  const ActionSpec({
    required this.name, required this.step, required this.title, required this.button, this.hint,
    this.lineMode = LineMode.none, this.refStep, this.photoOnDiff = false, this.requiredPhotoKinds = const [],
    this.allowPhotos = false, this.reason = Need.none, this.pickupTime = false, this.keeper = false,
    this.handoverCode = false, this.receiverName = false, this.gps = Need.optional,
    this.confirmOnly = false,
    this.danger = false, this.busTrip = false, this.noDiff = false, this.requireDiff = false, this.requirePhoto = false,
    this.noSignature = false, this.needsDoc, this.geoTarget, this.quickAll = false,
  });
}

const actionSpecs = <String, ActionSpec>{
  'schedule': ActionSpec(name: 'schedule', step: 4, title: 'Chốt lịch nhận hàng tại bến', button: 'Chốt lịch',
      hint: 'Chọn giờ có mặt tại điểm bàn giao ở bến và chuyến xe khách nếu đã biết.',
      pickupTime: true, busTrip: true, reason: Need.optional),
  'accept_hn': ActionSpec(name: 'accept_hn', step: 6, title: 'Nhận việc', button: 'Nhận việc', confirmOnly: true),
  'decline_hn': ActionSpec(name: 'decline_hn', step: 6, title: 'Từ chối việc', button: 'Từ chối',
      reason: Need.required, danger: true),
  // b7 (YCBS-01 §5.3): thủ kho xuất kho trên Lilog trước; tài xế xác nhận sau cùng, số phải khớp số đã xuất.
  // 1.1.2 "luồng đúng tròn" (22/12/2026): tờ khai ĐIỆN TỬ do XECA tự cấp khi kho tổng xuất kho — không chờ thủ kho in, không bắt buộc
  // ảnh tờ khai đã ký (bản giấy là tuỳ chọn; có thì vẫn chụp kèm được).
  'pick_up': ActionSpec(name: 'pick_up', step: 7, title: 'Nhận hàng tại kho tổng', button: 'Xác nhận đã nhận hàng',
      hint: 'Đếm từng lô cùng thủ kho theo tờ khai trên màn hình rồi chụp hàng đã lên xe. '
          'Đủ hàng: bấm "Đủ hàng, đúng số". Thiếu hàng: sửa số ở dòng bị thiếu rồi bấm "Báo thiếu hàng cho kho".',
      lineMode: LineMode.editable, allowPhotos: true, requiredPhotoKinds: ['goods'], noDiff: true, needsDoc: 'tokhai',
      quickAll: true),
  'report_pickup_diff': ActionSpec(name: 'report_pickup_diff', step: 7, title: 'Báo thiếu hàng cho kho',
      button: 'Gửi báo thiếu hàng',
      hint: 'Ghi số thực nhận ở dòng bị thiếu, ghi lý do và chụp ảnh. Thủ kho sẽ sửa lại số xuất kho, sau đó bạn nhận hàng theo số mới.',
      lineMode: LineMode.editable, allowPhotos: true, requireDiff: true, requirePhoto: true),
  'request_handover': ActionSpec(name: 'request_handover', step: 8, title: 'Yêu cầu bàn giao tại bến',
      button: 'Gửi yêu cầu bàn giao', reason: Need.optional, geoTarget: 'station',
      hint: 'Gửi khi đã tới điểm bàn giao tại bến, rồi đọc mã bàn giao cho tài xế đối tác. Nếu gửi từ xa thì ghi lý do.'),
  'receive_handover': ActionSpec(name: 'receive_handover', step: 9, title: 'Nhận hàng tại bến', button: 'Xác nhận nhận hàng',
      hint: 'Đếm từng lô theo tờ khai trên màn hình (có bản giấy thì ký liên 2). Đủ hàng: bấm "Đủ hàng, đúng số". '
          'Thiếu hoặc lệch: sửa số ở dòng đó, ghi lý do và chụp ảnh — tài xế XECA sẽ xác nhận biên bản.',
      lineMode: LineMode.editable, refStep: 7, photoOnDiff: true, allowPhotos: true, requiredPhotoKinds: ['goods'],
      handoverCode: true, quickAll: true),
  'confirm_diff_report': ActionSpec(name: 'confirm_diff_report', step: 9, title: 'Xác nhận biên bản chênh lệch tại bến',
      button: 'Xác nhận biên bản', confirmOnly: true, needsDoc: 'bbcl9',
      hint: 'Tài xế đối tác ghi nhận số khác số bạn đã nhận tại kho tổng. Kiểm lại cùng tài xế đối tác rồi xác nhận.'),
  'refuse_handover': ActionSpec(name: 'refuse_handover', step: 9, title: 'Từ chối nhận tại bến', button: 'Từ chối nhận',
      reason: Need.required, allowPhotos: true, requiredPhotoKinds: ['damage'], danger: true),
  'start_transit': ActionSpec(name: 'start_transit', step: 10, title: 'Bắt đầu vận chuyển về kho', button: 'Bắt đầu',
      confirmOnly: true),
  'request_stock_in': ActionSpec(name: 'request_stock_in', step: 11, title: 'Yêu cầu nhập kho trung chuyển',
      button: 'Gửi yêu cầu nhập kho', reason: Need.optional, geoTarget: 'warehouse',
      hint: 'Gửi khi xe đã về tới kho. Nếu gửi từ xa thì ghi lý do.'),
  'receive_px': ActionSpec(name: 'receive_px', step: 17, title: 'Nhận phiếu xuất kho 03 liên', button: 'Đã nhận phiếu',
      confirmOnly: true, needsDoc: 'px',
      hint: 'Nhận đủ 03 liên phiếu xuất kho do vận hành kho in, đối chiếu số phiếu trên màn hình.'),
  'ship': ActionSpec(name: 'ship', step: 17, title: 'Nhận hàng xuất kho', button: 'Xác nhận xuất kho',
      hint: 'Đối chiếu đúng lô, đúng số với phiếu xuất kho. Nếu lệch thì KHÔNG xác nhận — báo nhân viên kho để đổi lô.',
      lineMode: LineMode.exact),
  'deliver': ActionSpec(name: 'deliver', step: 18, title: 'Giao cho bưu điện', button: 'Xác nhận đã giao',
      hint: 'Đếm hàng cùng nhân viên bưu điện và ghi tên người nhận. Đủ hàng: bấm "Đủ hàng, đúng số". '
          'Thiếu hoặc lệch: sửa số ở dòng đó, ghi lý do và chụp ảnh.',
      lineMode: LineMode.editable, refStep: 17, receiverName: true, gps: Need.required, photoOnDiff: true, allowPhotos: true,
      noSignature: true, quickAll: true),
  'delivery_failed': ActionSpec(name: 'delivery_failed', step: 18, title: 'Không giao được', button: 'Báo không giao được',
      hint: 'Bưu điện đóng cửa / không có người nhận: chụp ảnh tại chỗ. Đơn giữ "đang giao" để giao lại.',
      reason: Need.required, allowPhotos: true, requiredPhotoKinds: ['other'], gps: Need.required, danger: true),
  'complete': ActionSpec(name: 'complete', step: 19, title: 'Hoàn tất giao', button: 'Hoàn tất',
      hint: 'Chụp 03 liên phiếu xuất kho đã ký (rõ chữ ký, tên) và ảnh hàng tại điểm giao.',
      allowPhotos: true, requiredPhotoKinds: ['receipt', 'goods']),
};

const photoKindLabel = {
  'goods': 'Ảnh hàng', 'receipt': 'Ảnh phiếu có chữ ký', 'tokhai': 'Ảnh tờ khai (nếu có bản giấy)', 'damage': 'Ảnh hàng hỏng / thiếu',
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

/// Ô chọn ngày nhận ở bước 4 (20/12/2026): cho chọn từ 7 ngày trước tới 60 ngày sau hôm nay; gợi ý mặc định là giờ đã chọn,
/// nếu chưa chọn thì ngày mong muốn của đơn (giữ giờ phút hiện tại), không có ngày mong muốn thì hiện tại. Không cộng thêm giờ.
({DateTime first, DateTime last, DateTime initial}) pickupPickerRange(DateTime now, {DateTime? picked, String? requestedDate}) {
  final today = DateTime(now.year, now.month, now.day);
  final first = today.subtract(const Duration(days: 7));
  final last = DateTime(today.year, today.month, today.day + 60, 23, 59);
  DateTime initial = picked ?? now;
  if (picked == null && requestedDate != null && requestedDate.length >= 10) {
    final want = DateTime.tryParse(requestedDate.substring(0, 10));
    if (want != null) initial = DateTime(want.year, want.month, want.day, now.hour, now.minute);
  }
  if (initial.isBefore(first)) initial = DateTime(first.year, first.month, first.day, initial.hour, initial.minute);
  if (initial.isAfter(last)) initial = DateTime(last.year, last.month, last.day, initial.hour, initial.minute);
  return (first: first, last: last, initial: initial);
}

/// Một lỗi của màn nhập: [field] = ô / mục bị lỗi (để viền đỏ, ghi chữ đỏ ngay dưới và cuộn tới); null = lỗi chung.
/// Câu chữ theo mẫu "thiếu gì — làm gì" (1.1.2+10).
class FormIssue {
  final String? field;
  final String message;
  const FormIssue(this.field, this.message);
  @override
  String toString() => message;
}

/// Tên ô / mục trên màn nhập — xếp theo thứ tự từ trên xuống của màn hình.
abstract final class F {
  static const doc = 'doc';
  static const pickupTime = 'pickupTime';
  static String line(String id) => 'line:$id';
  static String lineReason(String id) => 'lineReason:$id';
  static const diff = 'diff';
  static const keeper = 'keeper';
  static const receiverName = 'receiverName';
  static const handoverCode = 'handoverCode';
  static const busTrip = 'busTrip';
  static const reason = 'reason';
  static const photos = 'photos';
  static String photo(String kind) => 'photo:$kind';
  static const gps = 'gps';
  static bool isLine(String? f) => f != null && (f.startsWith('line:') || f.startsWith('lineReason:'));
}

/// Tên dòng hàng để đọc cho tài xế: tên hàng (không dùng mã hàng trần), kèm lô khi có nhiều dòng cùng tên.
String lineName(RequestDetail d, ReqLine l) {
  final name = l.productName.trim().isNotEmpty ? l.productName.trim() : l.productCode;
  final same = d.lines.where((o) => (o.productName.trim().isNotEmpty ? o.productName.trim() : o.productCode) == name).length;
  return same > 1 && (l.lot ?? '').isNotEmpty ? '$name (lô ${l.lot})' : name;
}

/// Cách gọi số tham chiếu và việc đang làm theo bước: "nhận 198, kho xuất 200".
({String verb, String refWord}) _lineWords(ActionSpec spec) => switch (spec.name) {
      'receive_handover' => (verb: 'nhận', refWord: 'tài xế XECA giao'),
      'deliver' => (verb: 'giao', refWord: 'kho xuất'),
      _ => (verb: 'nhận', refWord: 'kho xuất'),
    };

/// Ô số (1.1.2+10): để trống = giữ số tham chiếu; chỉ nhận số. Trả null khi chữ gõ chưa thành số (giữ số đang có).
num? qtyFromText(String text, num ref) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return ref;
  return num.tryParse(t);
}

/// Toạ độ phải ở gần và khoảng cách hiện tại (b8, b11). null = bước này không kiểm, hoặc máy chủ chưa gửi toạ độ.
class GeoCheck {
  final String label;
  final double radiusM;
  /// null = chưa lấy được vị trí máy.
  final double? distanceM;
  const GeoCheck(this.label, this.radiusM, this.distanceM);
  bool get far => distanceM != null && distanceM! > radiusM;
  bool get noFix => distanceM == null;
}

GeoCheck? geoCheck(ActionSpec spec, RequestDetail d, ActionFormState s) {
  final geo = d.geo;
  if (spec.geoTarget == null || geo == null) return null;
  final point = spec.geoTarget == 'station' ? geo.station : geo.warehouse;
  if (point == null) return null;
  final label = spec.geoTarget == 'station' ? 'điểm bàn giao tại bến' : 'kho ${d.job.hubName ?? 'trung chuyển'}';
  final dist = s.lat == null || s.lng == null ? null : distanceMeters(point.lat, point.lng, s.lat!, s.lng!);
  return GeoCheck(label, geo.radiusM, dist);
}

/// Khoảng cách haversine (mét) — cùng công thức với máy chủ (modules/xeca-khovan/lib/geo.js).
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double deg) => deg * pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final h = pow(sin(dLat / 2), 2) + cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(dLng / 2), 2);
  return 2 * r * asin(sqrt(h));
}

/// 480 → "480 m"; 1234 → "1,2 km".
String formatDistance(num m) => m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

/// Câu giải thích hiện cạnh ô lý do khi đang ở xa / chưa có vị trí (b8, b11).
String? geoExplain(GeoCheck? g) {
  if (g == null) return null;
  if (g.far) {
    return 'Bạn đang cách ${g.label} khoảng ${formatDistance(g.distanceM!)} (chỉ được gửi trong vòng ${formatDistance(g.radiusM)}). '
        'Muốn gửi từ đây thì ghi lý do bên dưới.';
  }
  if (g.noFix) return 'Máy chưa lấy được vị trí nên chưa biết bạn đã tới ${g.label} chưa. Bật Định vị rồi bấm "Lấy lại", hoặc ghi lý do bên dưới.';
  return null;
}

/// Kiểm tra phía app (báo sớm — máy chủ vẫn kiểm lại). Lỗi xếp theo thứ tự ô từ trên xuống của màn hình.
List<FormIssue> checkForm(ActionSpec spec, RequestDetail d, ActionFormState s) {
  final out = <FormIssue>[];
  void add(String? field, String message) => out.add(FormIssue(field, message));
  final ref = referenceQty(spec, d);
  final w = _lineWords(spec);
  if (spec.needsDoc != null) {
    final missing = switch (spec.needsDoc) {
      'tokhai' => d.doc('tokhai')?.status != 'issued'
          ? 'Kho tổng chưa xuất kho nên chưa có tờ khai — nhờ thủ kho xuất kho rồi mở lại màn này'
          : null,
      'px' => d.doc('px')?.status != 'printed' ? 'Kho chưa in phiếu xuất kho — nhờ nhân viên kho in phiếu rồi mở lại màn này' : null,
      'bbcl9' => d.doc('bbcl', step: 9)?.status != 'pending' ? 'Không còn biên bản nào chờ xác nhận — bấm mũi tên quay lại' : null,
      _ => null,
    };
    if (missing != null) add(F.doc, missing);
  }
  if (spec.pickupTime && s.pickupTime == null) {
    // 20/12/2026 (anh Toàn): bỏ "giờ nhận sau hiện tại ít nhất 4 giờ" — chỉ bắt buộc chọn ngày giờ.
    add(F.pickupTime, 'Chưa chọn ngày giờ nhận hàng — bấm dòng "Chọn ngày giờ nhận tại bến"');
  }
  if (spec.lineMode == LineMode.editable) {
    for (final l in d.lines) {
      final e = s.lines[l.id];
      if (e == null) continue;
      final r = ref[l.id] ?? 0;
      final name = lineName(d, l);
      if (e.qty < 0) {
        add(F.line(l.id), 'Dòng $name: số chưa đúng — gõ lại số thực ${w.verb}');
      } else if (e.qty > r) {
        add(F.line(l.id), 'Dòng $name: ${w.verb} ${_fmt(e.qty)}, nhiều hơn số ${w.refWord} ${_fmt(r)} — sửa lại, không quá ${_fmt(r)}');
      } else if (e.qty != r && e.reason.trim().isEmpty && !spec.noDiff) {
        add(F.lineReason(l.id), 'Dòng $name: ${w.verb} ${_fmt(e.qty)}, ${w.refWord} ${_fmt(r)} — ghi lý do thiếu');
      }
    }
  }
  if (spec.noDiff && hasDiff(spec, d, s)) {
    add(F.diff, d.driverActions.contains('report_pickup_diff')
        ? 'Số nhận khác số kho xuất — bấm "Báo thiếu hàng cho kho"'
        : 'Số nhận khác số kho xuất — gọi vận hành XECA để được hướng dẫn');
  }
  if (spec.requireDiff && !hasDiff(spec, d, s)) {
    add(F.diff, 'Chưa có dòng nào thiếu — sửa số ở dòng bị thiếu; nếu đủ hàng thì quay lại và bấm "Xác nhận đã nhận hàng"');
  }
  if (spec.keeper && s.keeperName.trim().isEmpty) add(F.keeper, 'Chưa ghi tên thủ kho — hỏi tên thủ kho rồi gõ vào ô');
  if (spec.receiverName && s.receiverName.trim().isEmpty) {
    add(F.receiverName, 'Chưa ghi tên người nhận — hỏi tên nhân viên bưu điện rồi gõ vào ô');
  }
  if (spec.handoverCode) {
    // Bắt buộc ở b9, kể cả khi hai bên cùng ngoại tuyến (YCBS-01 §5.4).
    if (s.handoverCode.isEmpty) {
      add(F.handoverCode, 'Chưa nhập mã bàn giao — nhờ tài xế XECA đọc mã 6 số');
    } else if (!RegExp(r'^\d{6}$').hasMatch(s.handoverCode)) {
      add(F.handoverCode, 'Mã bàn giao phải đủ 6 số — hỏi lại tài xế XECA');
    } else if (!handoverCodeMatches(d, s.handoverCode)) {
      add(F.handoverCode, 'Mã bàn giao chưa đúng — hỏi lại tài xế XECA rồi nhập lại');
    }
  }
  if (spec.busTrip && s.busTrip.trim().length > 50) add(F.busTrip, 'Tên chuyến xe dài quá — rút gọn còn tối đa 50 chữ');
  final g = geoCheck(spec, d, s);
  if (spec.reason == Need.required && s.reason.trim().isEmpty) {
    add(F.reason, 'Chưa ghi lý do — gõ lý do vào ô "Lý do"');
  } else if (g != null && g.far && s.reason.trim().isEmpty) {
    add(F.reason, 'Bạn đang cách ${g.label} khoảng ${formatDistance(g.distanceM!)} — ghi lý do vào ô "Lý do"');
  } else if (g != null && g.noFix && s.reason.trim().isEmpty) {
    add(F.gps, 'Chưa lấy được vị trí — bật Định vị rồi bấm "Lấy lại", hoặc ghi lý do vào ô "Lý do"');
  }
  if (s.photos.length > 10) add(F.photos, 'Đang có ${s.photos.length} ảnh, chỉ được 10 — bấm dấu × trên ảnh để xoá bớt');
  for (final kind in spec.requiredPhotoKinds) {
    if (!s.photos.any((p) => p.kind == kind)) {
      final label = photoKindLabel[kind] ?? 'Ảnh';
      add(F.photo(kind), 'Chưa chụp ${label[0].toLowerCase()}${label.substring(1)} — bấm "$label" để chụp');
    }
  }
  if (spec.requirePhoto && s.photos.isEmpty) add(F.photos, 'Chưa chụp ảnh — bấm "${photoKindLabel['damage']}" để chụp ít nhất 1 tấm');
  if (spec.photoOnDiff && hasDiff(spec, d, s) && s.photos.isEmpty) {
    add(F.photo('damage'), 'Có dòng thiếu / lệch — bấm "${photoKindLabel['damage']}" để chụp ít nhất 1 tấm');
  }
  if (spec.gps == Need.required && (s.lat == null || s.lng == null)) {
    add(F.gps, 'Chưa lấy được vị trí — bật Định vị rồi bấm "Lấy lại"');
  }
  return out;
}

/// Danh sách câu lỗi (rỗng = hợp lệ).
List<String> validateForm(ActionSpec spec, RequestDetail d, ActionFormState s) =>
    checkForm(spec, d, s).map((i) => i.message).toList();

/// Lỗi máy chủ trả về → gắn vào đúng ô và viết lại theo mẫu "thiếu gì — làm gì" khi nhận ra câu; không nhận ra thì giữ nguyên
/// (lỗi chung, hiện ở khối lỗi).
FormIssue serverIssue(String message) {
  final m = message.trim();
  if (m == 'Mã bàn giao không đúng') return const FormIssue(F.handoverCode, 'Mã bàn giao chưa đúng — hỏi lại tài xế XECA rồi nhập lại');
  if (m.startsWith('Phải nhập mã bàn giao') || m.startsWith('Thiếu mã bàn giao')) {
    return const FormIssue(F.handoverCode, 'Chưa nhập mã bàn giao — nhờ tài xế XECA đọc mã 6 số');
  }
  if (m == 'Bắt buộc ảnh hàng') return FormIssue(F.photo('goods'), 'Chưa chụp ảnh hàng — bấm "Ảnh hàng" để chụp');
  if (m == 'Phải nhập lý do') return const FormIssue(F.reason, 'Chưa ghi lý do — gõ lý do vào ô "Lý do"');
  final far = RegExp(r'^Vị trí cách (.+) (\d+) m \(> (\d+) m\): phải ghi lý do$').firstMatch(m);
  if (far != null) {
    return FormIssue(F.reason, 'Bạn đang cách ${far[1]} khoảng ${formatDistance(int.parse(far[2]!))} '
        '(chỉ được gửi trong vòng ${formatDistance(int.parse(far[3]!))}) — ghi lý do vào ô "Lý do"');
  }
  if (RegExp(r'^Cần toạ độ hiện tại tại .+, hoặc ghi lý do$').hasMatch(m)) {
    return const FormIssue(F.gps, 'Chưa lấy được vị trí — bật Định vị rồi bấm "Lấy lại", hoặc ghi lý do vào ô "Lý do"');
  }
  return FormIssue(null, m);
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
  return input;
}

String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
