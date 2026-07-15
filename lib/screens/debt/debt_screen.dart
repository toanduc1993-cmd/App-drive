import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/order.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// §4.7 — Công nợ: tổng công nợ + đơn còn nợ (xem, chưa thanh toán online).
class DebtScreen extends ConsumerStatefulWidget {
  const DebtScreen({super.key});

  @override
  ConsumerState<DebtScreen> createState() => _DebtScreenState();
}

class _DebtScreenState extends ConsumerState<DebtScreen> {
  late Future<(num, List<OrderSummary>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<(num, List<OrderSummary>)> _load() async {
    final api = ref.read(memberApiProvider);
    num debt = 0;
    try {
      final fin = await api.financeSummary();
      final lia = (fin['liabilities'] as Map?)?.cast<String, dynamic>();
      debt = (lia?['amount'] as num?) ?? (lia?['liabilities'] as num?) ?? (lia?['total'] as num?) ?? 0;
    } catch (_) {}
    List<OrderSummary> orders = const [];
    try {
      orders = await api.orders(limit: 50);
    } catch (_) {}
    final unpaid = orders.where((o) => o.outstanding > 0).toList();
    return (debt, unpaid);
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _future = f);
    await f;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Công nợ'),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<(num, List<OrderSummary>)>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final (debt, unpaid) = snap.data ?? (0, <OrderSummary>[]);
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: AppShadow.card),
                        child: Column(
                          children: [
                            Text('Tổng công nợ hiện tại', style: AppTheme.manrope(size: 14, weight: FontWeight.w600, color: AppColors.muted)),
                            const SizedBox(height: 8),
                            Text(formatVnd(debt), style: AppTheme.sora(size: 28, weight: FontWeight.w800, color: AppColors.red)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text('Đơn còn công nợ', style: AppTheme.sora(size: 17, weight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      if (unpaid.isEmpty)
                        AppCard(child: Text('Không có đơn còn nợ', style: AppTheme.manrope(color: AppColors.muted)))
                      else
                        ...unpaid.map(_orderTile),
                      const SizedBox(height: 20),
                      Text('Thanh toán trực tuyến sẽ có ở phiên bản sau. Vui lòng liên hệ nhân viên phụ trách để đối soát.',
                          textAlign: TextAlign.center, style: AppTheme.manrope(size: 13, color: AppColors.muted, height: 1.4)),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderTile(OrderSummary o) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.code.isEmpty ? 'Đơn #${o.id}' : o.code, style: AppTheme.sora(size: 15, weight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(o.paymentStatusText.isEmpty ? o.statusText : o.paymentStatusText, style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                ],
              ),
            ),
            Text(formatVnd(o.outstanding), style: AppTheme.sora(size: 17, weight: FontWeight.w800, color: AppColors.red)),
          ],
        ),
      ),
    );
  }
}
