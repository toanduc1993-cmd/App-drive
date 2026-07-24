import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// §4.12 — Báo cáo cơ bản cho thành viên: Top SP đã mua, Công nợ & thanh toán, Điểm & hạng.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late Future<_ReportData> _future;
  int _months = 6;

  static const _ranges = [3, 6, 12];

  Future<_ReportData> _load() async {
    final api = ref.read(memberApiProvider);
    Map<String, dynamic> top = const {};
    Map<String, dynamic> fin = const {};
    Map<String, dynamic> loy = const {};
    // Mỗi báo cáo độc lập: một cái lỗi không làm trắng cả màn.
    try {
      top = await api.reportTopProducts(months: _months, limit: 10);
    } catch (_) {}
    try {
      fin = await api.reportFinance();
    } catch (_) {}
    try {
      loy = await api.reportLoyalty(months: _months);
    } catch (_) {}
    return _ReportData(top: top, finance: fin, loyalty: loy);
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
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
          const SubHeader(title: 'Báo cáo của tôi'),
          _rangeBar(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<_ReportData>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final d = snap.data ?? const _ReportData(top: {}, finance: {}, loyalty: {});
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _financeCard(d.finance),
                      const SizedBox(height: 12),
                      _loyaltyCard(d.loyalty),
                      const SizedBox(height: 12),
                      _topProductsCard(d.top),
                      const SizedBox(height: 20),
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

  Widget _rangeBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          Text('Kỳ báo cáo', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
          const SizedBox(width: 12),
          for (final m in _ranges) ...[
            GestureDetector(
              onTap: () {
                if (_months == m) return;
                setState(() {
                  _months = m;
                  _future = _load();
                });
              },
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: _months == m ? AppColors.brand : AppColors.tintGrey,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('$m tháng',
                    style: AppTheme.manrope(
                        size: 13,
                        weight: FontWeight.w700,
                        color: _months == m ? Colors.white : AppColors.secondary)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Công nợ & thanh toán.
  Widget _financeCard(Map<String, dynamic> f) {
    final debt = (f['amount'] as num?) ?? (f['liabilities'] as num?) ?? 0;
    final totalValue = (f['total_value'] as num?) ?? 0;
    final paid = (f['paid'] as num?) ?? 0;
    final outstanding = (f['outstanding'] as num?) ?? 0;
    final orderCount = (f['order_count'] as num?)?.toInt() ?? 0;
    final unpaid = ((f['unpaid_orders'] as List?) ?? const []).length;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.account_balance_wallet_outlined, AppColors.red, AppColors.tintRed, 'Công nợ & thanh toán'),
          const SizedBox(height: 12),
          _bigStat('Công nợ hiện tại', formatVnd(debt), AppColors.red),
          const Divider(height: 22),
          _row('Tổng giá trị đã mua', formatVnd(totalValue)),
          _row('Đã thanh toán', formatVnd(paid)),
          _row('Còn phải trả', formatVnd(outstanding)),
          _row('Số đơn', '$orderCount đơn'),
          _row('Đơn chưa thanh toán đủ', '$unpaid đơn'),
        ],
      ),
    );
  }

  /// Điểm thưởng & hạng.
  Widget _loyaltyCard(Map<String, dynamic> l) {
    final balance = (l['balance'] as num?) ?? 0;
    final earned = (l['earned'] as num?) ?? 0;
    final spent = (l['spent'] as num?) ?? 0;
    final tier = (l['tier'] as Map?)?.cast<String, dynamic>();
    final tierName = (tier?['tier_name'] ?? tier?['tier_code'] ?? '—').toString();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.stars_rounded, AppColors.purple, AppColors.tintPurple, 'Điểm thưởng & hạng'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _bigStat('Điểm hiện có', _pt(balance), AppColors.purple)),
              Expanded(child: _bigStat('Hạng thành viên', tierName, AppColors.amber)),
            ],
          ),
          const Divider(height: 22),
          _row('Tích trong kỳ', '+${_pt(earned)}'),
          _row('Đã tiêu trong kỳ', spent > 0 ? '-${_pt(spent)}' : _pt(0)),
        ],
      ),
    );
  }

  /// Top sản phẩm đã mua.
  Widget _topProductsCard(Map<String, dynamic> t) {
    final items = ((t['items'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final totalValue = (t['total_value'] as num?) ?? 0;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.bar_chart_rounded, AppColors.green, AppColors.tintGreen, 'Top sản phẩm đã mua'),
          const SizedBox(height: 12),
          if (items.isEmpty)
            Text('Chưa có dữ liệu mua hàng trong kỳ', style: AppTheme.manrope(color: AppColors.muted))
          else ...[
            for (var i = 0; i < items.length; i++) _productRow(i, items[i], totalValue),
            const Divider(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Tổng giá trị', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
                Text(formatVnd(totalValue),
                    style: AppTheme.sora(size: 17, weight: FontWeight.w800, color: AppColors.brand)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _productRow(int i, Map<String, dynamic> p, num total) {
    final value = (p['value'] as num?) ?? 0;
    final qty = (p['quantity'] as num?) ?? 0;
    final ratio = total > 0 ? (value / total).clamp(0.0, 1.0).toDouble() : 0.0;
    final unit = (p['unit_name'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Text('${i + 1}.',
                    style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: AppColors.muted)),
              ),
              Expanded(
                child: Text('${p['name'] ?? p['code'] ?? ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.manrope(size: 14, height: 1.3)),
              ),
              const SizedBox(width: 8),
              Text(formatVnd(value), style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 22, top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Thanh tỉ trọng giá trị so với tổng — đọc nhanh SP nào chiếm nhiều nhất.
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 5,
                    backgroundColor: AppColors.line,
                    valueColor: const AlwaysStoppedAnimation(AppColors.green),
                  ),
                ),
                const SizedBox(height: 3),
                Text('${_num(qty)}${unit.isEmpty ? '' : ' $unit'} · ${(ratio * 100).toStringAsFixed(0)}%',
                    style: AppTheme.manrope(size: 12, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardTitle(IconData icon, Color color, Color bg, String text) => Row(
        children: [
          IconTile(icon: icon, color: color, bg: bg, size: 38, iconSize: 20),
          const SizedBox(width: 10),
          Text(text, style: AppTheme.manrope(size: 16, weight: FontWeight.w700)),
        ],
      );

  Widget _bigStat(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.manrope(size: 13, color: AppColors.muted)),
          const SizedBox(height: 3),
          Text(value, style: AppTheme.sora(size: 20, weight: FontWeight.w800, color: color)),
        ],
      );

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: AppTheme.manrope(size: 14, color: AppColors.secondary)),
            Text(value, style: AppTheme.manrope(size: 14, weight: FontWeight.w600)),
          ],
        ),
      );

  /// Số điểm (bỏ phần thập phân thừa).
  String _pt(num v) => '${_num(v)} điểm';

  String _num(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
}

class _ReportData {
  const _ReportData({required this.top, required this.finance, required this.loyalty});
  final Map<String, dynamic> top;
  final Map<String, dynamic> finance;
  final Map<String, dynamic> loyalty;
}
