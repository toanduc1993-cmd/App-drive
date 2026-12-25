import 'dart:math';

import '../utils/sha256.dart';
import 'models.dart';
import 'server_errors.dart';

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
  /// Nơi phải ở gần khi gửi (b8: 'station' = điểm bàn giao tại bến; b11: 'warehouse' = kho trung chuyển). Đợt B không tự tính
  /// khoảng cách: máy chủ từ chối vì vị trí thì mở phần lý do.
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
      lineMode: LineMode.editable, allowPhotos: true, requiredPhotoKinds: ['goods'], noDiff: true, needsDoc: 'tokhai'),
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
      handoverCode: true),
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
  'receive_px': ActionSpec(name: 'receive_px', step: 17, title: 'Nhận phiếu xuất kho 3 liên', button: 'Đã nhận phiếu',
      confirmOnly: true, needsDoc: 'px',
      hint: 'Nhận đủ 3 liên phiếu xuất kho do vận hành kho in, đối chiếu số phiếu trên màn hình.'),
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
      hint: 'Chụp 3 liên phiếu xuất kho đã ký (rõ chữ ký, tên) và ảnh hàng tại điểm giao.',
      allowPhotos: true, requiredPhotoKinds: ['receipt', 'goods']),
};

/// Chữ trên nút chụp của màn nhập theo thao tác và loại ảnh (1.3.0+22) — câu lỗi gọi đúng tên nút đang có trên màn.
String photoButton(String action, String kind) => switch (kind) {
      'goods' => 'Chụp ảnh hàng',
      'receipt' => 'Chụp phiếu đã ký',
      'damage' => action == 'refuse_handover' ? 'Chụp ảnh hư hỏng' : 'Chụp ảnh chỗ thiếu',
      'other' => 'Chụp ảnh tại chỗ',
      _ => 'Chụp ${(photoKindLabel[kind] ?? 'ảnh').toLowerCase()}',
    };

/// Tên ảnh trong câu lỗi ("Chưa chụp ảnh tại chỗ").
String _photoNoun(String action, String kind) => switch (kind) {
      'goods' => 'ảnh hàng',
      'receipt' => 'ảnh phiếu đã ký',
      'damage' => action == 'refuse_handover' ? 'ảnh chỗ hỏng' : 'ảnh chỗ thiếu',
      'other' => 'ảnh tại chỗ',
      _ => (photoKindLabel[kind] ?? 'ảnh').toLowerCase(),
    };

/// Hai lựa chọn "đủ / thiếu" ở đầu màn nhập (chữ trên nút) — câu lỗi dùng đúng chữ này.
({String ok, String short}) choiceLabels(ActionSpec spec, RequestDetail d) => spec.name == 'deliver'
    ? (ok: d.job.packsTotal == null ? 'Nhận đủ' : 'Nhận đủ ${d.job.packsTotal} kiện', short: 'Nhận thiếu')
    : (ok: 'Đủ hàng, đúng số', short: spec.name == 'receive_handover' ? 'Thiếu hoặc lệch' : 'Thiếu hàng');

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
  /// Đợt B: "Đủ hàng, đúng số" ('ok') hay "Thiếu hàng" ('short') — không chọn sẵn hộ tài xế.
  String? goodsChoice;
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

/// Ngày chọn sẵn ở màn "Hẹn giờ nhận ở bến" (1.3.0+21): ngày yêu cầu của đơn đã qua thì HÔM NAY; từ hôm nay trở đi thì giữ
/// ngày yêu cầu; không có / sai ngày yêu cầu thì null (chưa chọn).
DateTime? scheduleInitialDay(String? requestedDate, DateTime now) {
  if (requestedDate == null || requestedDate.length < 10) return null;
  final want = DateTime.tryParse(requestedDate.substring(0, 10));
  if (want == null) return null;
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(want.year, want.month, want.day);
  return day.isBefore(today) ? today : day;
}

/// Giờ đang chọn sớm hơn hiện tại: chỉ để hiện dòng vàng nhắc, KHÔNG chặn (tài xế vẫn chọn được giờ đã qua).
bool pickupTimePassed(DateTime? picked, DateTime now) => picked != null && picked.isBefore(now);

/// Ô chọn ngày nhận ở bước 4 (20/12/2026): cho chọn từ 7 ngày trước tới 60 ngày sau hôm nay; gợi ý mặc định là giờ đã chọn,
/// nếu chưa chọn thì ngày mong muốn của đơn (giữ giờ phút hiện tại; ngày đó đã qua thì hôm nay — 1.3.0+21),
/// không có ngày mong muốn thì hiện tại. Không cộng thêm giờ.
({DateTime first, DateTime last, DateTime initial}) pickupPickerRange(DateTime now, {DateTime? picked, String? requestedDate}) {
  final today = DateTime(now.year, now.month, now.day);
  final first = today.subtract(const Duration(days: 7));
  final last = DateTime(today.year, today.month, today.day + 60, 23, 59);
  DateTime initial = picked ?? now;
  final want = picked == null ? scheduleInitialDay(requestedDate, now) : null;
  if (want != null) initial = DateTime(want.year, want.month, want.day, now.hour, now.minute);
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
  static const choice = 'choice';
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
/// Rà đợt A (mục D): nhận nhiều hơn phiếu thì nói thêm phải báo ai — ở kho là thủ kho; tại bến không có thủ kho nên báo vận hành.
String overNote(String action) => switch (action) {
      'deliver' => '',
      'receive_handover' => '. Nếu nhận thừa thật thì báo vận hành XECA',
      _ => '. Nếu nhận thừa thật thì báo thủ kho',
    };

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
    add(F.pickupTime, 'Chưa chọn giờ nhận hàng — bấm một giờ ở mục "Lúc mấy giờ?"');
  }
  final choice = choiceLabels(spec, d);
  if (spec.quickAll && s.goodsChoice == null) {
    add(F.choice, 'Chưa chọn — bấm "${choice.ok}" hoặc "${choice.short}"');
  }
  if (spec.quickAll && s.goodsChoice == 'short' && !spec.noDiff && !hasDiff(spec, d, s)) {
    add(F.diff, 'Chưa sửa số ở mặt hàng thiếu — sửa số, hoặc chọn "${choice.ok}"');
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
        add(F.line(l.id),
            'Dòng $name: ${w.verb} ${_fmt(e.qty)}, nhiều hơn số ${w.refWord} ${_fmt(r)} — sửa lại, không quá ${_fmt(r)}${overNote(spec.name)}');
      } else if (e.qty != r && e.reason.trim().isEmpty && !spec.noDiff) {
        add(F.lineReason(l.id), 'Dòng $name: ${w.verb} ${_fmt(e.qty)}, ${w.refWord} ${_fmt(r)} — chọn lý do thiếu');
      }
    }
  }
  if (spec.noDiff && hasDiff(spec, d, s)) {
    add(F.diff, d.driverActions.contains('report_pickup_diff')
        ? 'Số nhận khác số kho xuất — bấm "${choice.short}" để báo cho kho'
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
  if (spec.reason == Need.required && s.reason.trim().isEmpty) add(F.reason, 'Chưa chọn lý do — bấm một lý do ở trên');
  if (s.photos.length > 10) add(F.photos, 'Đang có ${s.photos.length} ảnh, chỉ được 10 — bấm dấu × trên ảnh để xoá bớt');
  for (final kind in spec.requiredPhotoKinds) {
    if (!s.photos.any((p) => p.kind == kind)) {
      add(F.photo(kind), 'Chưa chụp ${_photoNoun(spec.name, kind)} — bấm "${photoButton(spec.name, kind)}" để chụp');
    }
  }
  if (spec.requirePhoto && s.photos.isEmpty) {
    add(F.photos, 'Chưa chụp ảnh — bấm "${photoButton(spec.name, 'damage')}" để chụp ít nhất 1 tấm');
  }
  if (spec.photoOnDiff && hasDiff(spec, d, s) && s.photos.isEmpty) {
    add(F.photo('damage'), 'Có dòng thiếu / lệch — bấm "${photoButton(spec.name, 'damage')}" để chụp ít nhất 1 tấm');
  }
  if (spec.gps == Need.required && (s.lat == null || s.lng == null)) {
    add(F.gps, 'Máy chưa lấy được vị trí — bật Định vị trên điện thoại rồi bấm lại nút');
  }
  return out;
}

/// Danh sách câu lỗi (rỗng = hợp lệ).
List<String> validateForm(ActionSpec spec, RequestDetail d, ActionFormState s) =>
    checkForm(spec, d, s).map((i) => i.message).toList();

/// Lỗi máy chủ trả về → gắn vào đúng ô, viết lại theo mẫu "thiếu gì — làm gì" (bảng ánh xạ ở server_errors.dart).
FormIssue serverIssue(String message, [RequestDetail? d]) => serverIssueFor(message, d);

/// Dựng `input` gửi `kv.request.act` (SPEC XECA §4.2).
/// Đợt B (B7) — bước 18 và 19 trên một màn: tổng số thực giao (0 = bưu điện từ chối hết → chỉ gửi deliver, đơn trả về kho).
num deliveredTotal(ActionSpec spec, RequestDetail d, ActionFormState s) {
  final ref = referenceQty(spec, d);
  return d.lines.fold<num>(0, (a, l) => a + (s.lines[l.id]?.qty ?? ref[l.id] ?? 0));
}

/// B7: gửi luôn "hoàn tất" (complete) sau "đã giao" (deliver) — có giao được hàng và tài xế không chọn "chụp sau".
bool deliverWithComplete(ActionSpec spec, RequestDetail d, ActionFormState s) =>
    spec.name == 'deliver' && deliveredTotal(spec, d, s) > 0;

/// B7: phần kiểm thêm của bước 19 khi gộp (ảnh phiếu, ảnh hàng — như màn "Chụp phiếu, hoàn tất").
List<FormIssue> completeIssues(ActionFormState s) => [
      for (final kind in actionSpecs['complete']!.requiredPhotoKinds)
        if (!s.photos.any((p) => p.kind == kind))
          FormIssue(F.photo(kind), kind == 'receipt'
              ? 'Chưa chụp phiếu — bấm "Chụp phiếu đã ký"; chưa chụp được thì bấm "Chưa chụp được phiếu? Lưu phần đã giao, chụp sau"'
              : 'Chưa chụp ảnh hàng — bấm "Chụp ảnh hàng" để chụp'),
    ];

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
