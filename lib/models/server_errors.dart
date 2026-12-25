import 'action_spec.dart';
import 'models.dart';

/// Đợt B — câu máy chủ từ chối, hiện theo mẫu hai ý "Vì sao" / "Bạn làm gì" (bản phác 3-chung-20-Empty).
///
/// Hai loại:
///  - lỗi gắn được vào một ô trên màn (thiếu ảnh, sai mã…) → [serverIssueFor] trả [FormIssue] có ô, hiện chữ đỏ tại ô;
///  - lỗi "chưa làm được bước này" (chưa tới lượt, đơn vừa đổi, chưa có phiếu…) → [blockedOf] trả [Blocked], hiện khung đè.
/// Bảng ánh xạ đầy đủ đưa vào báo cáo đợt B. Câu lạ (chưa có trong bảng) vẫn hiện nguyên văn ở ý "Vì sao".
class Blocked {
  final String why;
  final String todo;
  /// Sau khi tài xế bấm "Tôi hiểu rồi": tải lại đơn (đơn vừa đổi) / quay về danh sách (đơn không còn của mình).
  final BlockedThen then;
  const Blocked(this.why, this.todo, {this.then = BlockedThen.stay});
}

enum BlockedThen { stay, reload, toList }

/// Rà đợt A (mục D): lỗi không rõ khi gửi (không phải câu máy chủ, không vào được hàng đợi).
const kNotSent = 'Chưa gửi được. Kiểm tra mạng rồi bấm lại; vẫn không được thì gọi vận hành XECA';

const _keep = 'Những gì bạn vừa nhập và ảnh đã chụp vẫn được giữ, không phải làm lại.';

/// Theo mã lỗi máy chủ (`code` của ApiException) — không phụ thuộc câu chữ.
Blocked? blockedOfCode(String code) => switch (code) {
      'VERSION_CONFLICT' || 'INVALID_TRANSITION' =>
        const Blocked('đơn vừa thay đổi — có người vừa làm một bước của đơn này.', 'bấm "Tôi hiểu rồi", màn sẽ tải lại và hiện việc mới của đơn.',
            then: BlockedThen.reload),
      'NOT_FOUND' => const Blocked('đơn không còn giao cho bạn, hoặc đã bị huỷ.', 'quay về danh sách việc.', then: BlockedThen.toList),
      'FORBIDDEN' || 'FORBIDDEN_ROLE' => const Blocked('tài khoản đang dùng không được làm bước này.',
          'xem tên tài khoản ở góc trên màn hình; nếu sai thì chuyển sang đúng tài khoản rồi làm lại.'),
      'LOCKED' => const Blocked('đơn đang được người khác cập nhật.', 'chờ vài giây rồi bấm lại. $_keep'),
      'WAITING_COUNTERPART' => const Blocked('bên kia chưa làm xong bước của họ.', 'chờ; họ làm xong, điện thoại sẽ báo. $_keep'),
      'WAITING_SOURCE' => const Blocked('kho tổng chưa gửi đủ số liệu của đơn.', 'chờ kho; xong thì điện thoại sẽ báo. $_keep'),
      'UPGRADE_REQUIRED' => const Blocked('ứng dụng trên máy đã cũ.', 'cập nhật ứng dụng rồi làm lại.'),
      'OP_ID_REUSED' => const Blocked('thao tác này đã được gửi trước đó.', 'quay lại xem đơn — việc đã được ghi nhận.', then: BlockedThen.reload),
      _ => null,
    };

/// Câu máy chủ (trong `details` của lỗi VALIDATION) thuộc loại "chưa làm được bước này".
Blocked? blockedOfMessage(String message) {
  final m = message.trim();
  if (m.startsWith('Kho tổng BTCOM chưa xuất phiếu chuyển kho') || m.startsWith('Lilog chưa báo xuất kho')) {
    return const Blocked('kho tổng chưa xuất hàng xong.', 'chờ kho. $_keep');
  }
  if (m.startsWith('Đang chờ Lilog cập nhật số xuất kho')) {
    return const Blocked('kho đang sửa lại phiếu sau khi bạn báo thiếu.', 'chờ kho sửa xong, điện thoại sẽ báo; khi đó bấm lại "Xác nhận đã nhận hàng".');
  }
  if (m.startsWith('Đã báo không có hàng nào')) {
    return const Blocked('bạn đã báo kho là không có hàng nào của đơn.', 'không phải làm gì thêm — kho tổng sẽ huỷ đơn.');
  }
  // ycbs03.4: người nhận tại bến = tài xế đối tác được gán; máy chủ chặn bước 6 khi hồ sơ tài xế đó chưa có số.
  final noPhone = RegExp(r'^Tài xế (.+) chưa có số điện thoại — báo vận hành đối tác khai số').firstMatch(m);
  if (noPhone != null) {
    return Blocked('tài xế ${noPhone.group(1)} (người nhận tại bến) chưa có số điện thoại.',
        'báo vận hành đối tác khai số cho tài xế đó, rồi bấm lại. $_keep');
  }
  // Máy chủ cũ (trước ycbs03.4) còn gửi câu này.
  if (m.startsWith('Chưa có người nhận tại bến')) {
    return const Blocked('chưa có số điện thoại người nhận tại bến.', 'báo vận hành đối tác khai số, rồi bấm lại. $_keep');
  }
  if (m.startsWith('Không có biên bản chênh lệch')) {
    return const Blocked('biên bản đã được xác nhận hoặc không còn.', 'quay về danh sách việc.', then: BlockedThen.toList);
  }
  if (m.startsWith('Vận hành chưa in phiếu xuất kho')) {
    return const Blocked('kho chưa in phiếu xuất kho.', 'nhờ nhân viên kho in phiếu rồi bấm lại.');
  }
  if (m.startsWith('Phiếu quét được')) return Blocked('phiếu bạn quét không phải phiếu của đơn này ($m).', 'lấy đúng phiếu của đơn rồi làm lại.');
  if (m.startsWith('Chặng 2 phải xuất đúng số lượng')) {
    return const Blocked('hàng trên xe không khớp phiếu xuất kho.', 'đừng xác nhận — gọi kho đổi lại hàng hoặc sửa phiếu trước.');
  }
  if (m.startsWith('Tài xế chưa nhận phiếu xuất kho')) {
    return const Blocked('chưa ghi nhận bạn đã nhận phiếu xuất kho.', 'bấm lại "Xác nhận đã nhận hàng" — ứng dụng gửi lại phần nhận phiếu.');
  }
  return null;
}

/// Lỗi máy chủ gắn vào ô và viết lại theo mẫu "thiếu gì — làm gì", dùng tên hàng thay mã hàng. Không nhận ra → lỗi chung.
FormIssue serverIssueFor(String message, RequestDetail? d) {
  final m = message.trim();
  String nameOf(String code) {
    final l = d?.lines.where((l) => l.productCode == code || l.id == code).firstOrNull;
    return l == null ? code : lineName(d!, l);
  }

  String? lineIdOf(String code) => d?.lines.where((l) => l.productCode == code || l.id == code).firstOrNull?.id;

  var r = RegExp(r'^Dòng (.+) lệch \(([\d.,]+)/([\d.,]+)\) phải có lý do$').firstMatch(m);
  if (r != null) {
    final id = lineIdOf(r[1]!);
    return FormIssue(id == null ? null : F.lineReason(id), 'Dòng ${nameOf(r[1]!)}: đếm được ${r[2]}, phiếu ghi ${r[3]} — chọn lý do thiếu');
  }
  r = RegExp(r'^Dòng ([^:]+): ([\d.,]+) vượt số (.+?) ([\d.,]+)').firstMatch(m);
  if (r != null) {
    final id = lineIdOf(r[1]!);
    return FormIssue(id == null ? null : F.line(id), 'Dòng ${nameOf(r[1]!)}: ${r[2]} nhiều hơn số ${r[3]} ${r[4]} — sửa lại, không quá ${r[4]}');
  }
  r = RegExp(r'^(?:Thiếu số thực tế cho dòng|Số lượng dòng) (\S+)').firstMatch(m);
  if (r != null) {
    final id = lineIdOf(r[1]!);
    return FormIssue(id == null ? null : F.line(id), 'Dòng ${nameOf(r[1]!)}: số chưa đúng — gõ lại số đếm được');
  }
  r = RegExp(r'^Dòng ([^:]+): thiếu (số lô|hạn dùng)$').firstMatch(m);
  if (r != null) return FormIssue(null, 'Dòng ${nameOf(r[1]!)}: phiếu thiếu ${r[2]} — gọi kho bổ sung rồi làm lại');
  switch (m) {
    case 'Mã bàn giao không đúng':
      return const FormIssue(F.handoverCode, 'Mã chưa đúng — hỏi lại tài xế XECA rồi gõ lại');
    case 'Bắt buộc ảnh hàng':
    case 'Bắt buộc ảnh hàng tại điểm giao':
      return const FormIssue('photo:goods', 'Chưa có ảnh hàng — bấm "Chụp ảnh hàng"');
    case 'Bắt buộc ảnh biên bản/phiếu giao đã ký':
      return const FormIssue('photo:receipt', 'Chưa có ảnh phiếu đã ký — bấm "Chụp phiếu đã ký"');
    case 'Bắt buộc ảnh tại bưu điện':
      return const FormIssue('photo:other', 'Chưa có ảnh tại bưu điện — bấm "Chụp ảnh tại chỗ"');
    case 'Từ chối nhận phải có ảnh':
      return const FormIssue('photo:damage', 'Chưa có ảnh chỗ hỏng — bấm "Chụp ảnh hư hỏng"');
    case 'Báo chênh lệch phải có ảnh':
      return const FormIssue('photos', 'Chưa có ảnh chỗ thiếu — bấm "Chụp ảnh chỗ thiếu" ở dòng bị thiếu');
    case 'Phải nhập lý do':
      return const FormIssue(F.reason, 'Chưa chọn lý do — bấm một lý do ở trên');
    case 'Phải nhập tên người nhận VNPOST':
      return const FormIssue(F.receiverName, 'Chưa ghi tên người nhận — hỏi tên nhân viên bưu điện rồi gõ vào ô');
    case 'Phải chọn ngày giờ nhận hàng tại bến':
      return const FormIssue(F.pickupTime, 'Chưa chọn giờ — bấm một giờ ở mục "Lúc mấy giờ?"');
    case 'Chuyến xe tối đa 50 ký tự':
      return const FormIssue(F.busTrip, 'Tên chuyến xe dài quá — rút gọn còn tối đa 50 chữ');
    case 'Không có dòng nào lệch số đã xuất':
      return const FormIssue(F.diff, 'Chưa có mặt hàng nào thiếu — sửa số ở mặt hàng bị thiếu, đủ hàng thì quay lại chọn "Đủ hàng, đúng số"');
    case 'Cần toạ độ tại bưu điện':
      return const FormIssue(null, 'Máy chưa lấy được vị trí — bật Định vị trên điện thoại rồi bấm lại nút');
  }
  if (m.startsWith('Phải nhập mã bàn giao')) return const FormIssue(F.handoverCode, 'Chưa gõ mã — nhờ tài xế XECA đọc mã 6 số');
  if (m.startsWith('Số thực nhận khác số đã xuất')) {
    return const FormIssue(F.diff, 'Số đếm được khác số kho xuất — chọn "Thiếu hàng" để báo cho kho');
  }
  // Bước 8, 11: máy chủ từ chối vì vị trí → hiện tại ô lý do (đợt B không tự tính khoảng cách).
  final far = RegExp(r'^Vị trí cách (.+) (\d+) m \(> (\d+) m\): phải ghi lý do$').firstMatch(m);
  if (far != null) {
    return FormIssue(F.reason, 'Máy chủ thấy bạn còn cách ${far[1]} ${_meters(int.parse(far[2]!))} — nếu đã tới nơi, chọn lý do rồi bấm lại');
  }
  if (RegExp(r'^Cần toạ độ hiện tại tại .+, hoặc ghi lý do$').hasMatch(m)) {
    return const FormIssue(F.reason, 'Máy chưa lấy được vị trí — bật Định vị rồi bấm lại, hoặc chọn lý do');
  }
  return FormIssue(null, m);
}

String _meters(int m) => m < 1000 ? '$m m' : '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

/// Các câu máy chủ có trong bảng ánh xạ — dùng cho báo cáo và kiểm thử.
const knownServerSentences = [
  'Kho tổng BTCOM chưa xuất phiếu chuyển kho trên Lilog — chờ thủ kho xuất kho rồi nhận hàng',
  'Lilog chưa báo xuất kho — chưa có số đã xuất để đối chiếu',
  'Đang chờ Lilog cập nhật số xuất kho sau khi báo thiếu — chờ thủ kho xử lý, XECA sẽ cấp tờ khai mới',
  'Đã báo không có hàng nào — chờ BTCOM huỷ đơn',
  'Tài xế Demo · Tài xế đối tác chưa có số điện thoại — báo vận hành đối tác khai số.',
  'Chưa có người nhận tại bến (họ tên, số điện thoại) — báo vận hành đối tác nhập ở bước 3',
  'Không có biên bản chênh lệch tại bến chờ xác nhận',
  'Vận hành chưa in phiếu xuất kho',
  'Chặng 2 phải xuất đúng số lượng lệnh — lệch thì gửi "Đề xuất đổi lô / báo thiếu" trước',
  'Tài xế chưa nhận phiếu xuất kho 03 liên',
  'Mã bàn giao không đúng',
  'Phải nhập mã bàn giao 6 số do tài xế XECA đọc',
  'Bắt buộc ảnh hàng',
  'Bắt buộc ảnh hàng tại điểm giao',
  'Bắt buộc ảnh biên bản/phiếu giao đã ký',
  'Bắt buộc ảnh tại bưu điện',
  'Từ chối nhận phải có ảnh',
  'Báo chênh lệch phải có ảnh',
  'Phải nhập lý do',
  'Phải nhập tên người nhận VNPOST',
  'Phải chọn ngày giờ nhận hàng tại bến',
  'Chuyến xe tối đa 50 ký tự',
  'Không có dòng nào lệch số đã xuất',
  'Số thực nhận khác số đã xuất — dùng "Báo chênh lệch" để thủ kho điều chỉnh trên Lilog',
  'Cần toạ độ tại bưu điện',
  'Vị trí cách điểm bàn giao tại bến 2004 m (> 500 m): phải ghi lý do',
  'Cần toạ độ hiện tại tại điểm bàn giao tại bến, hoặc ghi lý do',
];
