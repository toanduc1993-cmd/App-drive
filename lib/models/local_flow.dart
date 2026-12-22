import 'action_spec.dart';

/// Luồng thao tác của tài xế — dùng để DỰ ĐOÁN trạng thái khi thao tác đang chờ đồng bộ (SPEC app §4.8),
/// để tài xế làm tiếp được khi ngoại tuyến (vd b9 → b10 → b11). Server vẫn là nơi quyết định.
/// [to] null: thao tác không đổi trạng thái (báo chênh lệch, xác nhận biên bản, nhận phiếu, không giao được);
/// [next] null: giữ danh sách thao tác đang có.
const driverFlow = <String, ({String? to, List<String>? next})>{
  'schedule': (to: 'scheduled', next: []),
  'accept_hn': (to: 'hn_accepted', next: ['pick_up', 'report_pickup_diff']),
  'decline_hn': (to: 'scheduled', next: []),
  'pick_up': (to: 'picked_up', next: ['request_handover']),
  // Chờ thủ kho nhập lại phần chênh, XECA cấp lại tờ khai điện tử — chưa nhận hàng được cho tới khi tải lại chi tiết.
  'report_pickup_diff': (to: null, next: []),
  'request_handover': (to: 'awaiting_handover', next: []),
  'receive_handover': (to: 'handed_over', next: ['start_transit']),
  'confirm_diff_report': (to: null, next: null),
  'refuse_handover': (to: 'handover_refused', next: []),
  'start_transit': (to: 'in_transit', next: ['request_stock_in']),
  'request_stock_in': (to: 'awaiting_stock_in', next: []),
  'receive_px': (to: null, next: ['ship']),
  'ship': (to: 'shipped', next: ['deliver', 'delivery_failed']),
  'deliver': (to: 'delivered', next: ['complete']),
  'delivery_failed': (to: null, next: null),
  'complete': (to: 'completed', next: []),
};

/// Khớp STATUS_TEXT_TPL của server (modules/xeca-khovan/lib/state-machine.js); {p} = đối tác của kho trung chuyển.
const statusTextTpl = <String, String>{
  'waiting_confirm': 'Chờ {p} xác nhận', 'confirmed': '{p} đã xác nhận', 'rejected': '{p} từ chối',
  'scheduled': 'Đã có lịch nhận', 'hn_assigned': 'Đã phân công tài xế XECA', 'hn_accepted': 'Tài xế XECA đã nhận việc',
  'picked_up': 'Đang chuyển ra bến', 'awaiting_handover': 'Chờ {p} nhận tại bến', 'handed_over': '{p} đã nhận tại bến',
  'handover_refused': 'Từ chối nhận tại bến', 'in_transit': 'Đang về kho {p}', 'awaiting_stock_in': 'Chờ nhập kho',
  'closed': 'Đã nhập kho {p}', 'assigned': 'Đã gán tài xế giao', 'shipped': 'Đã xuất kho – đang giao',
  'delivered': 'Đã giao – chờ biên bản', 'returned': 'Trả về kho', 'completed': 'Hoàn tất', 'archived': 'Đã nhận 02 liên',
  'cancelled': 'Đã huỷ',
};

String statusTextOf(String status, [String? partner]) {
  final tpl = statusTextTpl[status];
  if (tpl == null) return status;
  final p = (partner ?? '').trim().isEmpty ? 'đối tác' : partner!.trim();
  final t = tpl.replaceFirst('{p}', p);
  return t[0].toUpperCase() + t.substring(1);
}

String? _partnerOf(Map<String, dynamic> m) {
  final hub = m['hub'] is Map ? m['hub'] as Map : (m['hub_info'] is Map ? m['hub_info'] as Map : null);
  return hub?['partner']?.toString();
}

/// Áp thao tác vừa xếp hàng lên JSON chi tiết đã lưu (bản sao mới): trạng thái, thao tác kế tiếp,
/// mã bàn giao (b8) và mốc "chờ đồng bộ" mang số lượng (để form bước sau lấy đúng số tham chiếu).
Map<String, dynamic> applyLocally(Map<String, dynamic> detail, String action, Map<String, dynamic> input,
    {required DateTime at}) {
  final flow = driverFlow[action];
  if (flow == null) return detail;
  final out = Map<String, dynamic>.from(detail);
  final req = Map<String, dynamic>.from(out['request'] as Map);
  final to = flow.to ?? '${req['status']}';
  req['status'] = to;
  req['status_text'] = statusTextOf(to, _partnerOf(out));
  if (input['handover_code'] != null && action == 'request_handover') {
    final meta = Map<String, dynamic>.from((req['meta'] as Map?) ?? const {});
    meta['handover'] = {...?(meta['handover'] as Map?)?.cast<String, dynamic>(), 'code': input['handover_code']};
    req['meta'] = meta;
  }
  out['request'] = req;
  if (flow.next != null) out['driver_actions'] = flow.next;
  out['checkpoints'] = [
    ...((out['checkpoints'] as List?) ?? const []),
    {
      'step': actionSpecs[action]?.step ?? 0,
      'action': action,
      'to_status': to,
      'actor': '(chờ đồng bộ)',
      'client_time': at.toUtc().toIso8601String(),
      'late_sync': false,
      'lines': [
        for (final l in (input['lines'] as List? ?? const []))
          {'request_line': (l as Map)['request_line'], 'qty': l['qty'], 'reason': l['reason']},
      ],
      'photos': const [],
      'pending': true,
    },
  ];
  return out;
}

/// Áp lên 1 dòng trong danh sách "Việc của tôi" đã lưu.
Map<String, dynamic> applyToJob(Map<String, dynamic> job, String action) {
  final flow = driverFlow[action];
  if (flow == null) return job;
  final to = flow.to ?? '${job['status']}';
  return {...job, 'status': to, 'status_text': statusTextOf(to, _partnerOf(job)), if (flow.next != null) 'actions': flow.next};
}

/// Kết quả gửi 1 thao tác trong hàng đợi.
enum QueueOutcome {
  /// Mạng / máy chủ tạm lỗi / cần đăng nhập lại → giữ, gửi lại sau.
  retry,
  /// b9 đến trước b8 (hai bên cùng ngoại tuyến) → giữ, gửi lại sau (SPEC XECA §6.3).
  waiting,
  /// Server từ chối vì nghiệp vụ → báo tài xế lý do, bỏ khỏi hàng đợi.
  rejected,
}

const _businessErrors = {
  'VALIDATION', 'INVALID_TRANSITION', 'INVALID_ACTION', 'NOT_FOUND', 'FORBIDDEN_ROLE', 'LOCKED', 'OP_ID_REUSED',
  'VERSION_CONFLICT', 'INVALID_REQUEST',
};

QueueOutcome classifyError(String code) {
  // WAITING_SOURCE: Lilog chưa xuất kho xong ở b7 (SPEC XECA §3.1) — giữ, gửi lại sau như WAITING_COUNTERPART.
  // UPGRADE_REQUIRED: app cũ (YCBS-01 §12.3) — giữ thao tác, gửi lại sau khi cập nhật app.
  if (code == 'WAITING_COUNTERPART' || code == 'WAITING_SOURCE' || code == 'UPGRADE_REQUIRED') return QueueOutcome.waiting;
  if (_businessErrors.contains(code)) return QueueOutcome.rejected;
  return QueueOutcome.retry;
}
