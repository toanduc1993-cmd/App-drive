import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// §4.10/4.11 — Ví điểm: số dư + hạng + lịch sử tích/tiêu.
class WalletScreen extends ConsumerStatefulWidget {
  const WalletScreen({super.key});

  @override
  ConsumerState<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends ConsumerState<WalletScreen> {
  late Future<(num, Map<String, dynamic>?, List<Map<String, dynamic>>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<(num, Map<String, dynamic>?, List<Map<String, dynamic>>)> _load() async {
    final api = ref.read(memberApiProvider);
    num balance = 0;
    Map<String, dynamic>? tier;
    List<Map<String, dynamic>> history = const [];
    try {
      final w = await api.wallet();
      balance = (w['balance'] as num?) ?? 0;
    } catch (_) {}
    try {
      tier = await api.tier();
    } catch (_) {}
    try {
      history = await api.pointsHistory();
    } catch (_) {}
    return (balance, tier, history);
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
          const SubHeader(title: 'Ví điểm'),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<(num, Map<String, dynamic>?, List<Map<String, dynamic>>)>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final (balance, tier, history) = snap.data ?? (0 as num, null, <Map<String, dynamic>>[]);
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(gradient: AppGradients.hero, borderRadius: BorderRadius.circular(20)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Điểm tích lũy', style: AppTheme.manrope(size: 14, color: Colors.white70)),
                                if (tier != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(9)),
                                    child: Text('Hạng ${tier['tier_name'] ?? tier['tier_code'] ?? ''}',
                                        style: AppTheme.manrope(size: 12.5, weight: FontWeight.w700, color: Colors.white)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('${formatVnd(balance).replaceAll(' ₫', '')} điểm',
                                style: AppTheme.sora(size: 30, weight: FontWeight.w800, color: Colors.white)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text('Lịch sử điểm', style: AppTheme.sora(size: 17, weight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      if (history.isEmpty)
                        AppCard(child: Text('Chưa có giao dịch điểm', style: AppTheme.manrope(color: AppColors.muted)))
                      else
                        ...history.map(_txTile),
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

  Widget _txTile(Map<String, dynamic> t) {
    final amount = (t['amount'] as num?) ?? (t['points'] as num?) ?? 0;
    final positive = amount >= 0;
    final note = (t['note'] ?? t['description'] ?? t['reason'] ?? (positive ? 'Tích điểm' : 'Tiêu điểm')).toString();
    final time = (t['created_at'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Row(
          children: [
            IconTile(
              icon: positive ? Icons.add_rounded : Icons.remove_rounded,
              color: positive ? AppColors.green : AppColors.red,
              bg: positive ? AppColors.tintGreen : AppColors.tintRed,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(note, style: AppTheme.manrope(size: 15, weight: FontWeight.w600)),
                  if (time.isNotEmpty) Text(_fmt(time), style: AppTheme.manrope(size: 12, color: AppColors.muted)),
                ],
              ),
            ),
            Text('${positive ? '+' : ''}${amount.toStringAsFixed(0)}',
                style: AppTheme.sora(size: 16, weight: FontWeight.w800, color: positive ? AppColors.green : AppColors.red)),
          ],
        ),
      ),
    );
  }

  String _fmt(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    } catch (_) {
      return iso;
    }
  }
}
