import 'action_spec.dart';
import 'models.dart';

/// Nhãn tiếng Việt cho mọi thao tác ghi trong "Nhật ký các bước" (1.1.2+10) — không hiện tên kỹ thuật (lilog_shipped,
/// assign_hn…). Khớp tên thao tác của máy chủ (modules/xeca-khovan/lib/state-machine.js, ingest.js, transition.js).
const _logLabels = <String, String>{
  // Hệ thống / kho tổng
  'ingest': 'Nhận đơn từ kho tổng',
  'dispatch': 'Báo cho vận hành',
  'source_update': 'Kho tổng sửa đơn',
  'source_cancel': 'Kho tổng huỷ đơn',
  'lilog_shipped': 'Kho tổng đã xuất kho — có tờ khai',
  'lilog_adjusted': 'Kho tổng sửa số xuất kho — tờ khai mới',
  'lilog_lot_updated': 'Kho tổng sửa lô / hạn dùng',
  'lilog_shortage_declined': 'Thủ kho không đồng ý số báo thiếu — đếm lại',
  'pickup_shortage': 'Tài xế XECA báo thiếu hàng tại kho tổng',
  'pickup_empty': 'Tài xế XECA báo không có hàng của đơn',
  'system_notify': 'Hệ thống báo đã nhập kho',
  // Chặng 1 — vận hành
  'confirm': 'Đối tác xác nhận đơn',
  'reject': 'Đối tác từ chối đơn',
  'reassign_sn': 'Đổi tài xế đối tác',
  'set_receiver': 'Cập nhật người nhận tại bến',
  'assign_hn': 'Phân công tài xế XECA',
  'stock_in': 'Nhập kho trung chuyển',
  'report_weight_diff': 'Kho báo lệch khối lượng',
  'add_note': 'Ghi chú của vận hành',
  // Chặng 1 — tài xế
  'schedule': 'Chốt lịch nhận hàng tại bến',
  'accept_hn': 'Tài xế XECA nhận việc',
  'decline_hn': 'Tài xế XECA từ chối việc',
  'pick_up': 'Tài xế XECA nhận hàng tại kho tổng',
  'report_pickup_diff': 'Tài xế XECA báo thiếu hàng cho kho',
  'request_handover': 'Yêu cầu bàn giao tại bến',
  'receive_handover': 'Tài xế đối tác nhận hàng tại bến',
  'confirm_diff_report': 'Tài xế XECA xác nhận biên bản chênh lệch',
  'refuse_handover': 'Tài xế đối tác từ chối nhận tại bến',
  'start_transit': 'Bắt đầu chở về kho',
  'request_stock_in': 'Yêu cầu nhập kho',
  // Chặng 2
  'propose_lot_change': 'Kho đề xuất đổi lô',
  'assign_trip': 'Gán chuyến giao',
  'unassign_trip': 'Gỡ chuyến giao',
  'print_px': 'In phiếu xuất kho',
  'receive_px': 'Tài xế nhận phiếu xuất kho',
  'set_packs': 'Ghi tổng số kiện',
  'ship': 'Xuất kho đi giao',
  'deliver': 'Giao cho bưu điện',
  'delivery_failed': 'Không giao được',
  'return_to_warehouse': 'Trả hàng về kho',
  'complete': 'Hoàn tất giao',
  'archive': 'Kho nhận lại 02 liên phiếu',
  'receive_copy3': 'XECA nhận liên 3',
};

/// Nhãn của một dòng nhật ký. Thao tác chưa có trong danh sách: ghi "Cập nhật đơn", không hiện tên kỹ thuật.
String logLabel(String action) => _logLabels[action] ?? 'Cập nhật đơn';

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
    'completed' => 'Đang chờ vận hành kho $p nhận lại 02 liên phiếu.',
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
