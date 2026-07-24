import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/order.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import 'order_detail_screen.dart';

/// TRK-01/02 — Đơn hàng của tôi + lọc trạng thái. Style theo prototype.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late Future<List<OrderSummary>> _future;
  int _filter = 0;

  /// Tab khớp NHÓM trạng thái do server gom (bt.member.order.status_groups).
  /// null = tất cả. Lọc ở SERVER nên không còn đoán trạng thái bằng so chuỗi như trước.
  static const _filters = <({String label, String? group})>[
    (label: 'Tất cả', group: null),
    (label: 'Đã xác nhận', group: 'confirmed'),
    (label: 'Đang giao', group: 'delivering'),
    (label: 'Đã giao', group: 'delivered'),
    (label: 'Đã hủy', group: 'canceled'),
  ];

  Future<List<OrderSummary>> _fetch() =>
      ref.read(memberApiProvider).orders(limit: 50, group: _filters[_filter].group);

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  void _reload() => setState(() => _future = _fetch());

  Future<void> _refresh() async {
    final f = _fetch();
    setState(() => _future = f);
    await f; // để spinner kéo-làm-mới chờ tới khi tải xong
  }

  /// Bọc nội dung (rỗng/lỗi/loading) trong vùng CUỘN ĐƯỢC để luôn kéo làm mới được.
  Widget _fill(Widget child) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(height: c.maxHeight, child: Center(child: child)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Đặt đơn thành công ở tab Giỏ → tải lại danh sách đơn.
    ref.listen(ordersRefreshProvider, (_, __) => _reload());
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          _header(),
          Expanded(child: _list()),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFEEF1F5)))),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Đơn hàng của tôi', style: AppTheme.sora(size: 21, weight: FontWeight.w800)),
              const SizedBox(height: 13),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _filters.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 9),
                  itemBuilder: (_, i) {
                    final on = i == _filter;
                    return GestureDetector(
                      onTap: () => setState(() { _filter = i; _future = _fetch(); }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: on ? AppColors.brand : Colors.white,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: on ? AppColors.brand : AppColors.line),
                        ),
                        child: Text(_filters[i].label, style: AppTheme.manrope(size: 14, weight: FontWeight.w700, color: on ? Colors.white : AppColors.secondary)),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list() {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<OrderSummary>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return _fill(const CircularProgressIndicator());
          if (snap.hasError) return _fill(ErrorView(message: '${snap.error}', onRetry: _refresh));
          final orders = snap.data ?? const <OrderSummary>[];
          if (orders.isEmpty) {
            return _fill(Text('Chưa có đơn hàng nào', style: AppTheme.manrope(color: AppColors.muted)));
          }
          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            itemCount: orders.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => _card(orders[i]),
          );
        },
      ),
    );
  }

  Widget _card(OrderSummary o) {
    return AppCard(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: o.id, orderCode: o.code))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(o.code.isEmpty ? 'Đơn #${o.id}' : o.code, style: AppTheme.sora(size: 15, weight: FontWeight.w800)),
              const Spacer(),
              StatusBadge(text: o.displayStatus),
            ],
          ),
          const SizedBox(height: 4),
          Text(o.createdAt != null ? 'Ngày đặt ${_date(o.createdAt!)}' : 'Đơn hàng', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Tổng tiền', style: AppTheme.manrope(size: 14, color: AppColors.secondary)),
              Text(formatVnd(o.totalCost), style: AppTheme.sora(size: 19, weight: FontWeight.w800, color: AppColors.brand)),
            ],
          ),
        ],
      ),
    );
  }

  String _date(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    } catch (_) {
      return iso;
    }
  }
}
