import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../models/action_spec.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/net_monitor.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/account_badge.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import '../account/account_screen.dart';
import 'job_detail_screen.dart';

/// "Việc của tôi" — tab Đang làm / Đã xong (SPEC app tài xế §4.2).
class JobsScreen extends ConsumerStatefulWidget {
  const JobsScreen({super.key});

  @override
  ConsumerState<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends ConsumerState<JobsScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Quay lại app → làm mới (việc có thể vừa được giao).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(jobsProvider);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('Việc của tôi'),
            // Chạm vào tài khoản để chuyển (SPEC §4.6); tắt nhiều tài khoản thì mở màn Tài khoản.
            AccountBadge(
              onTap: AppConfig.instance.multiAccountEnabled
                  ? () => showAccountSwitcher(context, ref)
                  : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
            ),
          ]),
          toolbarHeight: 72,
          actions: [
            IconButton(
              tooltip: 'Tài khoản',
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Đang làm'), Tab(text: 'Đã xong')]),
        ),
        body: const TabBarView(children: [_JobList(filter: 'active'), _JobList(filter: 'done')]),
      ),
    );
  }
}

class _JobList extends ConsumerWidget {
  const _JobList({required this.filter});
  final String filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(jobsProvider(filter));
    Future<void> refresh() async => ref.invalidate(jobsProvider(filter));
    return RefreshIndicator(
      onRefresh: refresh,
      child: jobs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [SizedBox(height: 400, child: ErrorView(message: '$e', onRetry: refresh))]),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (filter == 'active') const _RejectedCard(),
            _SavedAtLine(filter: filter),
            if (list.isEmpty)
              SizedBox(
                height: 360,
                child: Center(
                  child: Text(filter == 'active' ? 'Chưa có việc nào được giao.\nKéo xuống để làm mới.' : 'Chưa có việc đã xong.',
                      textAlign: TextAlign.center, style: AppTheme.manrope(color: AppColors.secondary)),
                ),
              ),
            for (final j in list) ...[
              // "Xác nhận biên bản chênh lệch" chỉ nhắc khi đơn thật sự có biên bản đang chờ (1.1.2+10).
              if (j.actions.contains('confirm_diff_report'))
                Consumer(
                  builder: (context, ref, _) => JobCard(
                      job: j, onChanged: refresh, pendingDiffReport: ref.watch(pendingDiffReportProvider(j.id)).valueOrNull ?? false),
                )
              else
                JobCard(job: j, onChanged: refresh),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

/// Không có mạng: cho biết dữ liệu đang xem được lưu lúc nào (SPEC §4.8).
class _SavedAtLine extends ConsumerWidget {
  const _SavedAtLine({required this.filter});
  final String filter;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListenableBuilder(
      listenable: NetMonitor.instance,
      builder: (context, _) {
        if (NetMonitor.instance.isOnline) return const SizedBox.shrink();
        final at = ref.watch(jobsSavedAtProvider(filter)).valueOrNull;
        if (at == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('Dữ liệu đã lưu, cập nhật lúc ${formatDateTime(at.toIso8601String())}',
              style: AppTheme.manrope(size: 12.5, color: AppColors.secondary)),
        );
      },
    );
  }
}

/// Thao tác bị server từ chối khi đồng bộ: hiện lý do, tài xế xem lại và làm lại theo trạng thái mới (URD 8.1).
class _RejectedCard extends ConsumerWidget {
  const _RejectedCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = TokenStorage.normalize(ref.watch(sessionProvider).me?.username ?? '');
    return ListenableBuilder(
      listenable: SyncQueue.instance,
      builder: (context, _) {
        final items = SyncQueue.instance.rejectedFor(account);
        if (items.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.tintRed, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Việc chưa được ghi nhận (${items.length}) — xem lý do rồi làm lại',
                  style: AppTheme.manrope(size: 14, weight: FontWeight.w800, color: AppColors.red)),
              for (final i in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${i.requestCode} · ${i.title}'),
                  subtitle: Text(i.error ?? ''),
                  trailing: TextButton(onPressed: () => SyncQueue.instance.dismiss(i), child: const Text('Đã hiểu')),
                ),
            ]),
          ),
        );
      },
    );
  }
}

/// Thẻ 1 việc: mã, chặng, trạng thái, điểm lấy → giao, mốc thời gian, nút việc cần làm.
class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.job, this.onChanged, this.pendingDiffReport = false});
  final Job job;
  /// Có biên bản chênh lệch tại bến đang chờ tài xế XECA xác nhận.
  final bool pendingDiffReport;
  final Future<void> Function()? onChanged;

  Future<void> _open(BuildContext context) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: job.id)));
    await onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final next = job.actions
        .where((a) => a != 'confirm_diff_report' || pendingDiffReport)
        .map((a) => actionSpecs[a])
        .whereType<ActionSpec>()
        .where((s) => !s.danger)
        .toList();
    final when = job.leg == 1
        ? (job.pickupTime != null ? 'Nhận tại bến: ${formatDateTime(job.pickupTime)}' : 'Ngày mong muốn: ${formatDate(job.requestedDate)}')
        : 'Ngày giao: ${formatDate(job.requestedDate)}';
    return AppCard(
      onTap: () => _open(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(job.code, style: AppTheme.sora(size: 16))),
            StatusBadge(text: job.statusText),
          ]),
          const SizedBox(height: 4),
          Text('Chặng ${job.leg} · ${job.legLabel}', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
          const SizedBox(height: 10),
          _placeRow(Icons.upload_outlined, job.pickup.name),
          _placeRow(Icons.download_outlined, job.drop.name),
          const SizedBox(height: 6),
          Text(when, style: AppTheme.manrope(size: 13, weight: FontWeight.w600)),
          if (next.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.arrow_forward),
                label: Text('Cần làm: ${next.first.title}'),
                onPressed: () => _open(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _placeRow(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          Icon(icon, size: 18, color: AppColors.muted),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: AppTheme.manrope(size: 14))),
        ]),
      );
}
