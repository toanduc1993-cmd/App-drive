/// Tóm tắt đơn hàng cho danh sách theo dõi (TRK-01/02) + công nợ (§4.7).
class OrderSummary {
  final int id;
  final String code;
  final String statusText;
  final num totalCost;
  final num totalReceivable;
  final num received;
  final String paymentStatusText;
  final String? createdAt;

  const OrderSummary({
    required this.id,
    required this.code,
    required this.statusText,
    required this.totalCost,
    this.totalReceivable = 0,
    this.received = 0,
    this.paymentStatusText = '',
    this.createdAt,
  });

  /// Còn nợ của đơn (phải thu - đã thu).
  num get outstanding {
    final o = totalReceivable - received;
    return o > 0 ? o : 0;
  }

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
        id: (j['id'] as num).toInt(),
        code: (j['code'] ?? '').toString(),
        statusText: (j['status_text'] ?? '').toString(),
        totalCost: (j['total_cost'] as num?) ?? 0,
        totalReceivable: (j['total_receivable'] as num?) ?? 0,
        received: (j['received'] as num?) ?? 0,
        paymentStatusText: (j['payment_status_text'] ?? '').toString(),
        createdAt: j['created_at']?.toString(),
      );
}
