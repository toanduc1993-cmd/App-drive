import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/cart_line.dart';
import '../../models/member_address.dart';
import '../../providers/cart_provider.dart';
import '../../providers/providers.dart';
import '../../providers/region_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/cart_helpers.dart';
import '../../utils/format.dart';
import '../../widgets/ui_kit.dart';
import '../account/address_list_screen.dart';

/// ORD-06 — Xác nhận đơn: địa chỉ giao, ngày giao mong muốn, ghi chú → gửi đơn.
///
/// Đặt ĐÚNG [lines] được truyền vào — màn này không tự quyết đặt gì:
///  · [fromCart] = true  → dòng ĐANG CHỌN trong giỏ; đặt xong CHỈ xóa các dòng đó,
///    phần còn lại của giỏ giữ nguyên (chọn vài SP để đặt, không phải cả giỏ).
///  · [fromCart] = false → "Mua ngay" từ trang chi tiết SP; dòng chưa vào giỏ nên
///    không đụng tới giỏ.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key, required this.lines, this.fromCart = false});
  final List<CartLine> lines;
  final bool fromCart;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _notes = TextEditingController();
  DateTime? _deliveryDate;
  bool _submitting = false;
  Map<String, dynamic>? _preview;
  MemberAddress? _address;
  bool _loadingAddress = true;

  @override
  void initState() {
    super.initState();
    _runPreview();
    _loadDefaultAddress();
  }

  Future<void> _loadDefaultAddress() async {
    try {
      final list = await ref.read(memberApiProvider).addresses();
      if (!mounted) return;
      setState(() {
        _address = list.isEmpty ? null : list.firstWhere((a) => a.isDefault, orElse: () => list.first);
        _loadingAddress = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingAddress = false);
    }
  }

  Future<void> _pickAddress() async {
    final picked = await Navigator.of(context).push<MemberAddress>(
      MaterialPageRoute(builder: (_) => AddressListScreen(pickMode: true, selectedId: _address?.addressId)),
    );
    if (picked != null && mounted) setState(() => _address = picked);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _runPreview() async {
    final region = ref.read(regionProvider).current;
    if (region == null || widget.lines.isEmpty) return;
    try {
      final data = await ref.read(memberApiProvider).preview(widget.lines.map((l) => l.toApiLine()).toList());
      // Đồng bộ giá đã chọn bậc từ server để dòng SP + tổng tiền khớp đơn sẽ tạo.
      final previewLines = (data['lines'] as List?) ?? const [];
      if (widget.fromCart) {
        ref.read(cartProvider.notifier).applyPreviewPrices(region.id, previewLines); // ghi lại giỏ
      } else {
        applyPreviewPricesTo(widget.lines, previewLines); // dòng rời — không ghi vào giỏ
      }
      if (mounted) setState(() => _preview = data);
    } catch (_) {}
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _deliveryDate ?? now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
    );
    if (d != null) setState(() => _deliveryDate = d);
  }

  Future<void> _placeOrder(int regionId, List<CartLine> lines) async {
    setState(() => _submitting = true);
    try {
      final res = await ref.read(memberApiProvider).createOrder(
            lines: lines.map((l) => l.toApiLine()).toList(),
            notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
            expectedDelivery: _deliveryDate?.toIso8601String(),
            address: _address?.addressId,
          );
      // Chỉ xóa ĐÚNG các dòng vừa đặt — SP không chọn vẫn nằm lại trong giỏ.
      // "Mua ngay" (fromCart=false): dòng chưa từng vào giỏ → không đụng giỏ.
      if (widget.fromCart) ref.read(cartProvider.notifier).removeLines(regionId, lines);
      ref.read(ordersRefreshProvider.notifier).state++;
      if (!mounted) return;
      Navigator.of(context).pop(true); // báo cart đóng
      ScaffoldMessenger.of(context).showSnackBar(
        // Mã đơn (BE sinh theo sequence) — không hiện id kỹ thuật cho người dùng.
        SnackBar(content: Text('Đã gửi đơn hàng ${res['code'] ?? ''}'.trim()), backgroundColor: AppColors.green),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.red));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final region = ref.watch(regionProvider).current;
    final lines = widget.lines;
    final subtotal = lines.fold<num>(0, (p, l) => p + l.lineTotal);
    final total = (_preview?['total_receivable'] as num?) ?? (_preview?['total_cost'] as num?) ?? subtotal;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Xác nhận đơn hàng'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Địa chỉ giao (chọn từ sổ địa chỉ)
                AppCard(
                  onTap: _pickAddress,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.location_on_outlined, size: 18, color: AppColors.brand),
                        const SizedBox(width: 6),
                        Text('ĐỊA CHỈ GIAO HÀNG', style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: AppColors.muted)),
                        const Spacer(),
                        Text(_address == null ? 'Chọn' : 'Đổi', style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: AppColors.brand)),
                        const Icon(Icons.chevron_right, size: 18, color: AppColors.brand),
                      ]),
                      const SizedBox(height: 10),
                      if (_loadingAddress)
                        Text('Đang tải địa chỉ...', style: AppTheme.manrope(size: 14, color: AppColors.muted))
                      else if (_address == null)
                        Text('Chưa có địa chỉ giao — chạm để thêm/chọn', style: AppTheme.manrope(size: 14, color: AppColors.red))
                      else ...[
                        if (_address!.label.isNotEmpty)
                          Text(_address!.label, style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: AppColors.brand)),
                        // Người nhận của chính địa chỉ này — đơn sẽ giao cho người/số máy này.
                        if (_address!.contactLine.isNotEmpty)
                          Text(_address!.contactLine, style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
                        Text(_address!.displayText.isEmpty ? _address!.line1 : _address!.displayText,
                            style: AppTheme.manrope(size: 15, weight: FontWeight.w600, height: 1.4)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Ngày giao
                AppCard(
                  onTap: _pickDate,
                  child: Row(
                    children: [
                      const IconTile(icon: Icons.event_outlined, color: AppColors.amber, bg: AppColors.tintAmber, size: 40, iconSize: 21),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Ngày giao mong muốn', style: AppTheme.manrope(size: 15, weight: FontWeight.w600)),
                            Text(_deliveryDate == null ? 'Chọn ngày (không bắt buộc)' : DateFormat('dd/MM/yyyy').format(_deliveryDate!),
                                style: AppTheme.manrope(size: 13, color: _deliveryDate == null ? AppColors.muted : AppColors.brand)),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Color(0xFFB8C2CF)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Ghi chú
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ghi chú đơn hàng', style: AppTheme.manrope(size: 15, weight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _notes,
                        maxLines: 2,
                        style: AppTheme.manrope(size: 15),
                        decoration: const InputDecoration(hintText: 'VD: Giao giờ hành chính...'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Sản phẩm
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sản phẩm (${lines.length})', style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      ...lines.map((l) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                ProductThumb(url: l.image, fallbackText: l.code, size: 40),
                                const SizedBox(width: 10),
                                Expanded(child: Text('${l.name} × ${l.quantity}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.manrope(size: 14))),
                                const SizedBox(width: 8),
                                Text(formatVnd(l.lineTotal), style: AppTheme.manrope(size: 14, weight: FontWeight.w600)),
                              ],
                            ),
                          )),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Thanh tổng + đặt
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFEEF1F5))),
              boxShadow: [BoxShadow(color: Color(0x0F122850), blurRadius: 20, offset: Offset(0, -6))],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tổng thanh toán', style: AppTheme.manrope(size: 13, color: AppColors.muted)),
                        Text(formatVnd(total), style: AppTheme.sora(size: 22, weight: FontWeight.w800, color: AppColors.brand)),
                      ],
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 190,
                      child: FilledButton(
                        onPressed: _submitting || lines.isEmpty || region == null || _address == null ? null : () => _placeOrder(region.id, lines),
                        child: _submitting
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(_address == null ? 'Chọn địa chỉ giao' : 'Đặt hàng'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
