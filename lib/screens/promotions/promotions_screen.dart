import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// PRM-01 — Chương trình khuyến mãi đang áp dụng.
class PromotionsScreen extends ConsumerStatefulWidget {
  const PromotionsScreen({super.key});

  @override
  ConsumerState<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends ConsumerState<PromotionsScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(memberApiProvider).promotions();
  }

  Future<void> _refresh() async {
    final f = ref.read(memberApiProvider).promotions();
    setState(() => _future = f);
    await f;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Khuyến mãi'),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final items = snap.data ?? const [];
                  if (items.isEmpty) {
                    return ListView(children: [
                      const SizedBox(height: 120),
                      Icon(Icons.local_offer_outlined, size: 64, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      Center(child: Text('Chưa có chương trình khuyến mãi', style: AppTheme.manrope(color: AppColors.muted))),
                    ]);
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => _tile(items[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> p) {
    final name = (p['name'] ?? p['title'] ?? 'Chương trình khuyến mãi').toString();
    final desc = (p['notes'] ?? p['description'] ?? p['note'] ?? '').toString();
    final from = (p['effective_date'] ?? p['from_date'] ?? '').toString();
    final to = (p['expires_date'] ?? p['to_date'] ?? '').toString();
    return AppCard(
      radius: 18,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconTile(icon: Icons.local_offer_rounded, color: AppColors.red, bg: AppColors.tintRed, size: 48, iconSize: 24),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppTheme.manrope(size: 16, weight: FontWeight.w700, height: 1.3)),
                if (desc.isNotEmpty) ...[const SizedBox(height: 4), Text(desc, style: AppTheme.manrope(size: 14, color: AppColors.secondary, height: 1.35))],
                if (from.isNotEmpty || to.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Hiệu lực: ${_d(from)}${to.isNotEmpty ? ' → ${_d(to)}' : ''}', style: AppTheme.manrope(size: 12.5, color: AppColors.muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _d(String iso) {
    if (iso.isEmpty) return '';
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    } catch (_) {
      return iso;
    }
  }
}
