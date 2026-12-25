import 'action_spec.dart';
import 'models.dart';

/// Khi tài khoản này chưa tới lượt: "Đang chờ (ai) (làm gì)" theo trạng thái đơn (1.1.2+10), thay cho câu
/// "Chưa có việc cần làm ở bước này". [partner]: tên đối tác của kho trung chuyển.
String waitingText(RequestDetail d) {
  final p = (d.job.hubPartner ?? '').trim().isEmpty ? 'đối tác' : d.job.hubPartner!.trim();
  final leg1 = d.job.leg == 1;
  return switch (d.job.status) {
    'waiting_confirm' => leg1 ? 'Đang chờ vận hành $p xác nhận đơn.' : 'Đang chờ vận hành kho $p xác nhận lệnh giao.',
    'confirmed' => leg1 ? 'Đang chờ tài xế $p chốt lịch nhận hàng tại bến.' : 'Đang chờ vận hành kho $p gán chuyến giao.',
    'rejected' => '$p đã từ chối đơn — không còn việc ở đơn này.',
    'scheduled' => 'Đang chờ vận hành XECA phân công tài xế XECA.',
    'hn_assigned' => 'Đang chờ tài xế XECA nhận việc.',
    'hn_accepted' => d.doc('tokhai') == null
        ? 'Đang chờ kho tổng xuất kho, sau đó tài xế XECA nhận hàng.'
        : 'Đang chờ tài xế XECA nhận hàng tại kho tổng.',
    'picked_up' => 'Đang chờ tài xế XECA chở hàng ra bến và gửi yêu cầu bàn giao.',
    'awaiting_handover' => 'Đang chờ tài xế $p nhận hàng tại bến.',
    'handover_refused' => 'Tài xế $p đã từ chối nhận tại bến — đang chờ vận hành XECA xử lý.',
    'handed_over' => 'Đang chờ tài xế $p bắt đầu chở hàng về kho.',
    'in_transit' => 'Đang chờ tài xế $p về tới kho và gửi yêu cầu nhập kho.',
    'awaiting_stock_in' => 'Đang chờ vận hành kho $p nhập kho.',
    'closed' => 'Hàng đã nhập kho $p — đơn đã xong.',
    'assigned' => d.doc('px') == null ? 'Đang chờ vận hành kho $p in phiếu xuất kho.' : 'Đang chờ tài xế $p nhận phiếu và nhận hàng xuất kho.',
    'shipped' => 'Đang chờ tài xế $p giao hàng cho bưu điện.',
    'delivered' => 'Đang chờ tài xế $p chụp phiếu đã ký để hoàn tất.',
    'returned' => 'Hàng đã trả về kho — đang chờ kho tổng quyết định.',
    'completed' => 'Đang chờ vận hành kho $p nhận lại 2 liên phiếu.',
    'archived' => 'Đơn đã xong.',
    'cancelled' => 'Đơn đã huỷ — không còn việc ở đơn này.',
    _ => 'Đang chờ người khác làm bước tiếp theo.',
  };
}

/// Các nút thao tác thật sự hiện cho tài xế: máy chủ quyết định ([RequestDetail.driverActions]); riêng "Xác nhận biên bản
/// chênh lệch" chỉ hiện khi có biên bản đang chờ (máy chủ trả nút này suốt từ lúc bàn giao tới khi đóng đơn).
List<ActionSpec> visibleActions(RequestDetail d) => d.driverActions
    .where((a) => a != 'confirm_diff_report' || d.doc('bbcl', step: 9)?.status == 'pending')
    .map((a) => actionSpecs[a])
    .whereType<ActionSpec>()
    .toList();
