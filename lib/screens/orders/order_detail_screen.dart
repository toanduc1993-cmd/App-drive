import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/cart_line.dart';
import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// TRK-02 — Chi tiết đơn: trạng thái + các dòng hàng + đặt lại đơn (ORD-03).
class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId, this.orderCode});
  final int orderId;

  /// Mã đơn đã biết từ màn danh sách — hiện ngay trên tiêu đề, không phải chờ tải xong.
  final String? orderCode;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  late Future<Map<String, dynamic>> _future;
  bool _reordering = false;

  /// Mã đơn lấy được sau khi tải chi tiết (nguồn đúng nhất).
  String? _loadedCode;

  /// Nhãn đơn cho tiêu đề/thông báo: ưu tiên mã đơn; chưa có mã thì mới dùng id kỹ thuật.
  String get _orderLabel {
    final code = _loadedCode ?? widget.orderCode;
    return (code != null && code.isNotEmpty) ? code : 'Đơn #${widget.orderId}';
  }

  @override
  void initState() {
    super.initState();
    _future = ref.read(memberApiProvider).readOrder(widget.orderId).then((o) {
      final code = (o['code'] ?? '').toString();
      if (code.isNotEmpty && mounted) setState(() => _loadedCode = code);
      return o;
    });
  }

  Future<void> _reorder() async {
    final region = ref.read(regionProvider).current;
    if (region == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vui lòng chọn khu vực trước')));
      return;
    }
    setState(() => _reordering = true);
    try {
      final raw = await ref.read(memberApiProvider).reorder(widget.orderId);
      final cart = ref.read(cartProvider.notifier);
      // Key các dòng của đơn cũ → giỏ chỉ tick đúng chúng, SP khác đang có trong giỏ
      // vẫn nằm đó nhưng KHÔNG bị đặt kèm.
      final keys = <String>{};
      for (final l in raw) {
        final unit = (l['unit'] as num?)?.toInt() ?? 0;
        if (unit <= 0) continue;
        final product = (l['product'] as num).toInt();
        // setLine (GHI ĐÈ) chứ không addLine (cộng dồn): đặt lại đơn 2 chai mà giỏ đang
        // có 10 chai thì phải ra 2 chai — đúng đơn cũ, không phải 12.
        cart.setLine(
          region.id,
          CartLine(
            product: product,
            code: (l['code'] ?? '').toString(),
            name: (l['name'] ?? '').toString(),
            price: (l['price'] as num?) ?? 0,
            unit: unit,
            unitName: (l['unit_name'] ?? '').toString(),
            quantity: (l['quantity'] as num?)?.toInt() ?? 1,
          ),
        );
        keys.add('$product|$unit');
      }
      final added = keys.length;
      if (!mounted) return;
      // Messenger phải lấy TRƯỚC khi pop — sau pop context này đã rời cây widget.
      final messenger = ScaffoldMessenger.of(context);
      if (added == 0) {
        messenger.showSnackBar(const SnackBar(
          content: Text('Đơn này không còn sản phẩm nào đặt lại được'), backgroundColor: AppColors.red));
        return;
      }
      // Đặt lại đơn = nạp giỏ → đưa thẳng người dùng sang giỏ hàng, không bắt tự bấm tab.
      // Chỉ tick SP của đơn này để bấm đặt là ra đúng đơn cũ.
      ref.read(cartFocusProvider.notifier).state = keys;
      ref.read(homeTabProvider.notifier).state = HomeTab.cart;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text('Đã thêm $added sản phẩm vào giỏ (${region.name})'), backgroundColor: AppColors.green),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.red));
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  /// TRK-02 — Timeline lịch sử đơn (mới nhất trên cùng). Server chỉ trả mốc thời gian + hành động,
  /// KHÔNG có username nhân viên nội bộ.
  Widget _historyCard(List<dynamic> raw) {
    final items = raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList().reversed.toList();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Lịch sử đơn hàng', style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Cột mốc: chấm + đường nối (mốc mới nhất tô đậm).
                  Column(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(top: 4),
                        decoration: BoxDecoration(
                          color: i == 0 ? AppColors.brand : AppColors.line,
                          shape: BoxShape.circle,
                        ),
                      ),
                      if (i != items.length - 1)
                        Expanded(child: Container(width: 2, color: AppColors.line)),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${items[i]['action'] ?? ''}',
                              style: AppTheme.manrope(
                                  size: 14,
                                  weight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                                  height: 1.3)),
                          Text(_dateTime('${items[i]['created_at'] ?? ''}'),
                              style: AppTheme.manrope(size: 12, color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _dateTime(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
    } catch (_) {
      return iso;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          SubHeader(title: _orderLabel),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return ErrorView(message: '${snap.error}');
                }
                final o = snap.data ?? const {};
                final lines = (o['lines'] as List?) ?? const [];
                final total = (o['total_receivable'] as num?) ?? (o['total_cost'] as num?) ?? 0;
                final addr = (o['shipping_address_text'] ?? '').toString();
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(_orderLabel, style: AppTheme.sora(size: 18, weight: FontWeight.w800))),
                              StatusBadge(text: '${o['member_status_text'] ?? o['status_text'] ?? ''}'),
                            ],
                          ),
                          if ((o['created_at'] ?? '').toString().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('${o['created_at']}', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                          ],
                          if (addr.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.location_on_outlined, size: 18, color: AppColors.brand),
                                const SizedBox(width: 6),
                                Expanded(child: Text(addr, style: AppTheme.manrope(size: 14, height: 1.4))),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Sản phẩm (${lines.length})', style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          ...lines.map((raw) {
                            final l = (raw as Map).cast<String, dynamic>();
                            final qty = (l['quantity'] as num?) ?? 0;
                            final price = (l['price'] as num?) ?? 0;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${l['product_code'] ?? ''}', style: AppTheme.manrope(size: 12, weight: FontWeight.w700, color: AppColors.brand)),
                                        Text('${l['product_name'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.manrope(size: 14, height: 1.3)),
                                        const SizedBox(height: 2),
                                        Text('$qty ${l['unit_display_name'] ?? ''} × ${formatVnd(price)}', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(formatVnd(price * qty), style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
                                ],
                              ),
                            );
                          }),
                          const Divider(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Tổng cộng', style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
                              Text(formatVnd(total), style: AppTheme.sora(size: 20, weight: FontWeight.w800, color: AppColors.brand)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (((o['history'] as List?) ?? const []).isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _historyCard((o['history'] as List).cast<dynamic>()),
                    ],
                  ],
                );
              },
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFEEF1F5))),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: OutlinedButton.icon(
                  onPressed: _reordering ? null : _reorder,
                  icon: _reordering
                      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh_rounded),
                  label: const Text('Đặt lại đơn này'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
