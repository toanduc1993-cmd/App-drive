import 'action_spec.dart';

/// Luồng thao tác của tài xế — dùng để DỰ ĐOÁN trạng thái khi thao tác đang chờ đồng bộ (SPEC app §4.8),
/// để tài xế làm tiếp được khi ngoại tuyến (vd b9 → b10 → b11). Server vẫn là nơi quyết định.
const driverFlow = <String, ({String to, List<String> next})>{
  'schedule': (to: 'scheduled', next: []),
  'accept_hn': (to: 'hn_accepted', next: ['pick_up']),
  'decline_hn': (to: 'scheduled', next: []),
  'pick_up': (to: 'picked_up', next: ['request_handover']),
  'request_handover': (to: 'awaiting_handover', next: []),
  'receive_handover': (to: 'handed_over', next: ['start_transit']),
  'refuse_handover': (to: 'handover_refused', next: []),
  'start_transit': (to: 'in_transit', next: ['request_stock_in']),
  'request_stock_in': (to: 'awaiting_stock_in', next: []),
  'ship': (to: 'shipped', next: ['deliver']),
  'deliver': (to: 'delivered', next: ['complete']),
  'complete': (to: 'completed', next: []),
};

/// Khớp STATUS_TEXT của server (modules/xeca-khovan/lib/state-machine.js).
const statusText = <String, String>{
  'waiting_confirm': 'Chờ đối tác xác nhận', 'confirmed': 'Đối tác đã xác nhận', 'rejected': 'Đối tác từ chối',
  'scheduled': 'Đã có lịch nhận', 'hn_assigned': 'Đã phân công tài xế XECA', 'hn_accepted': 'Tài xế XECA đã nhận việc',
  'picked_up': 'Đang chuyển ra bến', 'awaiting_handover': 'Chờ đối tác nhận tại bến', 'handed_over': 'Đối tác đã nhận tại bến',
  'handover_refused': 'Từ chối nhận tại bến', 'in_transit': 'Đang về kho trung chuyển', 'awaiting_stock_in': 'Chờ nhập kho',
  'closed': 'Đã nhập kho trung chuyển', 'assigned': 'Đã gán tài xế giao', 'shipped': 'Đã xuất kho – đang giao',
  'delivered': 'Đã giao – chờ biên bản', 'returned': 'Trả về kho', 'completed': 'Hoàn tất', 'archived': 'Đã lưu biên bản',
  'cancelled': 'Đã huỷ',
};

/// Áp thao tác vừa xếp hàng lên JSON chi tiết đã lưu (bản sao mới): trạng thái, thao tác kế tiếp,
/// mã bàn giao (b8) và mốc "chờ đồng bộ" mang số lượng (để form bước sau lấy đúng số tham chiếu).
Map<String, dynamic> applyLocally(Map<String, dynamic> detail, String action, Map<String, dynamic> input,
    {required DateTime at}) {
  final flow = driverFlow[action];
  if (flow == null) return detail;
  final out = Map<String, dynamic>.from(detail);
  final req = Map<String, dynamic>.from(out['request'] as Map);
  req['status'] = flow.to;
  req['status_text'] = statusText[flow.to] ?? flow.to;
  if (input['handover_code'] != null && action == 'request_handover') {
    final meta = Map<String, dynamic>.from((req['meta'] as Map?) ?? const {});
    meta['handover'] = {...?(meta['handover'] as Map?)?.cast<String, dynamic>(), 'code': input['handover_code']};
    req['meta'] = meta;
  }
  out['request'] = req;
  out['driver_actions'] = flow.next;
  out['checkpoints'] = [
    ...((out['checkpoints'] as List?) ?? const []),
    {
      'step': actionSpecs[action]?.step ?? 0,
      'action': action,
      'to_status': flow.to,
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
  return {...job, 'status': flow.to, 'status_text': statusText[flow.to] ?? flow.to, 'actions': flow.next};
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
  if (code == 'WAITING_COUNTERPART' || code == 'WAITING_SOURCE') return QueueOutcome.waiting;
  if (_businessErrors.contains(code)) return QueueOutcome.rejected;
  return QueueOutcome.retry;
}
