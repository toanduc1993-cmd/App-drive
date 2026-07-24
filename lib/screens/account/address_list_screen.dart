import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/member_address.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import 'address_form_screen.dart';

/// ACC §4.6 — Sổ địa chỉ giao hàng: xem/thêm/sửa/xóa. Khi [pickMode]=true, chạm 1 địa chỉ sẽ
/// trả về địa chỉ đó (dùng ở màn Xác nhận đơn để chọn nơi giao).
class AddressListScreen extends ConsumerStatefulWidget {
  const AddressListScreen({super.key, this.pickMode = false, this.selectedId});
  final bool pickMode;
  final int? selectedId; // address_id đang chọn (pickMode)

  @override
  ConsumerState<AddressListScreen> createState() => _AddressListScreenState();
}

class _AddressListScreenState extends ConsumerState<AddressListScreen> {
  late Future<List<MemberAddress>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(memberApiProvider).addresses();
  }

  void _reload() => setState(() => _future = ref.read(memberApiProvider).addresses());

  Future<void> _add() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const AddressFormScreen()));
    if (ok == true) _reload();
  }

  Future<void> _edit(MemberAddress a) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => AddressFormScreen(address: a)));
    if (ok == true) _reload();
  }

  Future<void> _delete(MemberAddress a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Xóa địa chỉ'),
        content: Text('Xóa "${a.displayText}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(memberApiProvider).addressRemove(a.id);
      _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          SubHeader(title: widget.pickMode ? 'Chọn địa chỉ giao' : 'Sổ địa chỉ giao hàng'),
          Expanded(
            child: FutureBuilder<List<MemberAddress>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _reload);
                final items = snap.data ?? const [];
                if (items.isEmpty) {
                  return _empty();
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [for (final a in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: _tile(a))],
                );
              },
            ),
          ),
          Container(
            decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFEEF1F5)))),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: OutlinedButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: const Text('Thêm địa chỉ mới'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(color: const Color(0xFFEAF0F7), borderRadius: BorderRadius.circular(26)),
              child: const Icon(Icons.location_off_outlined, size: 42, color: Color(0xFF9DB0C6)),
            ),
            const SizedBox(height: 18),
            Text('Chưa có địa chỉ giao hàng', style: AppTheme.sora(size: 18, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Thêm địa chỉ để chọn khi đặt hàng.', textAlign: TextAlign.center, style: AppTheme.manrope(size: 14, color: AppColors.muted)),
          ],
        ),
      ),
    );
  }

  Widget _tile(MemberAddress a) {
    final selected = widget.pickMode && widget.selectedId == a.addressId;
    return AppCard(
      onTap: widget.pickMode ? () => Navigator.of(context).pop(a) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            selected ? Icons.check_circle_rounded : Icons.location_on_outlined,
            color: selected ? AppColors.green : AppColors.brand,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (a.label.isNotEmpty) ...[
                      _chip(a.label, AppColors.brand, AppColors.tintBlue),
                      const SizedBox(width: 6),
                    ],
                    if (a.isDefault) _chip('Mặc định', AppColors.green, AppColors.tintGreen),
                  ],
                ),
                if (a.label.isNotEmpty || a.isDefault) const SizedBox(height: 6),
                Text(a.displayText.isEmpty ? a.line1 : a.displayText, style: AppTheme.manrope(size: 15, height: 1.4)),
                if (a.contactLine.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(a.contactLine, style: AppTheme.manrope(size: 13, weight: FontWeight.w600, color: AppColors.secondary)),
                ],
              ],
            ),
          ),
          if (!widget.pickMode)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: AppColors.muted),
              onSelected: (v) => v == 'edit' ? _edit(a) : _delete(a),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Sửa')),
                PopupMenuItem(value: 'delete', child: Text('Xóa', style: TextStyle(color: AppColors.red))),
              ],
            ),
        ],
      ),
    );
  }

  Widget _chip(String t, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
        child: Text(t, style: AppTheme.manrope(size: 11.5, weight: FontWeight.w700, color: fg)),
      );
}
