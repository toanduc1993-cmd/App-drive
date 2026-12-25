/// Đợt B — lý do chọn bằng nút có sẵn (+ ô "Ghi thêm nếu cần"). Gửi lên máy chủ vẫn là một chuỗi lý do như hiện nay:
/// `lý do đã chọn` hoặc `lý do đã chọn: ghi thêm`.
const otherReason = 'Lý do khác';

/// Lý do cho cả thao tác (ô `reason`).
List<String> actionReasons(String action) => switch (action) {
      'decline_hn' => const ['Bận việc khác', 'Xe hỏng', 'Không kịp giờ', otherReason],
      'refuse_handover' => const ['Hàng vỡ, móp nặng', 'Sai mặt hàng', 'Thiếu quá nhiều', otherReason],
      'delivery_failed' => const ['Bưu điện đóng cửa', 'Không có người nhận', 'Bưu điện không nhận', otherReason],
      'request_handover' => const ['Đã tới bến, máy báo sai vị trí', 'Hẹn bàn giao ở chỗ khác', otherReason],
      'request_stock_in' => const ['Đã tới kho, máy báo sai vị trí', 'Kho hẹn nhận ở chỗ khác', otherReason],
      _ => const [otherReason],
    };

/// Lý do thiếu / lệch của một dòng hàng.
List<String> lineReasons(String action) => switch (action) {
      'report_pickup_diff' => const ['Giao thiếu', 'Hàng vỡ, móp', otherReason],
      'deliver' => const ['Bưu điện nhận thiếu', 'Hàng vỡ, móp', otherReason],
      _ => const ['Thiếu hàng', 'Hàng vỡ, móp', otherReason],
    };

/// Ghép lý do gửi máy chủ.
String composeReason(String? chip, String note) {
  final n = note.trim();
  if (chip == null) return n;
  return n.isEmpty ? chip : '$chip: $n';
}

/// Tách lại (khi mở lại màn đã có lý do).
({String? chip, String note}) splitReason(String reason, List<String> options) {
  for (final o in options) {
    if (reason == o) return (chip: o, note: '');
    if (reason.startsWith('$o: ')) return (chip: o, note: reason.substring(o.length + 2));
  }
  return (chip: reason.trim().isEmpty ? null : otherReason, note: reason);
}
