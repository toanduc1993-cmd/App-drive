import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../config/app_config.dart';
import '../../models/job_view.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/api_client.dart';
import '../../services/net_monitor.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/account_badge.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/error_view.dart';
import '../../widgets/flow_kit.dart';
import '../account/account_screen.dart';
import 'job_detail_screen.dart';
import '../../widgets/top_notice.dart';
import 'open_action.dart';
import 'step_screens.dart' show handleRunError;

/// "Việc của tôi" (đợt B, bản phác 01 / 10 / 20): không còn thẻ lọc. Thứ tự: việc mới chờ nhận, cần làm ngay, đang chờ người
/// khác, dòng "Đã xong hôm nay". Nút trên thẻ vào thẳng việc cần làm; "Xem đơn" mới mở chi tiết.
class JobsScreen extends ConsumerStatefulWidget {
  const JobsScreen({super.key});

  @override
  ConsumerState<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends ConsumerState<JobsScreen> with WidgetsBindingObserver {
  final _search = TextEditingController();
  String _q = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  /// Quay lại app → làm mới (việc có thể vừa được giao).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(jobsProvider);
  }

  Future<void> _refresh() async => ref.invalidate(jobsProvider);

  void _account() => AppConfig.instance.multiAccountEnabled
      ? showAccountSwitcher(context, ref)
      : Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen()));

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(jobsProvider('active'));
    final doneList = ref.watch(jobsProvider('done')).valueOrNull ?? const <Job>[];
    return Scaffold(
      appBar: AppBar(
        title: const BarTitle('Việc của tôi'),
        toolbarHeight: 64,
        actions: [
          Padding(padding: const EdgeInsets.only(right: 4), child: Center(child: AccountBadge(onTap: _account))),
          IconButton(
            tooltip: 'Tài khoản',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: active.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [SizedBox(height: 400, child: ErrorView(message: '$e', onRetry: _refresh))]),
          data: (list) => _body(list, doneList),
        ),
      ),
    );
  }

  Widget _body(List<Job> list, List<Job> doneList) {
    final now = DateTime.now();
    final groups = <JobGroup, List<Job>>{for (final g in JobGroup.values) g: []};
    for (final j in list) {
      // Biên bản chênh lệch: chỉ coi là việc khi chi tiết đã lưu cho thấy đang chờ (máy chủ trả nút này suốt tới khi đóng đơn).
      final diff = j.actions.contains('confirm_diff_report') && (ref.watch(pendingDiffReportProvider(j.id)).valueOrNull ?? false);
      groups[groupOf(j, pendingDiff: diff, cached: ref.watch(cachedDetailProvider(j.id)).valueOrNull?.job)]!.add(j);
    }
    final finished = {for (final j in [...groups[JobGroup.done]!, ...doneList]) j.id: j}.values.toList();
    final today = finished.where((j) {
      final t = doneAt(j);
      return t != null && t.year == now.year && t.month == now.month && t.day == now.day;
    }).toList();
    final searching = _q.trim().isNotEmpty;
    final empty = list.isEmpty || groups[JobGroup.done]!.length == list.length;

    final children = <Widget>[
      const OfflineStrip(),
      const _RejectedCard(),
      const _SavedAtLine(),
      // Ô tìm chỉ hiện khi có từ 6 đơn (1.3.0+22).
      if (list.length >= kSearchFrom || searching)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            key: const Key('job-search'),
            controller: _search,
            style: AppTheme.manrope(size: 16),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Tìm 5 số cuối mã đơn hoặc tên hàng',
              suffixIcon: _q.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xoá',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _search.clear();
                        _q = '';
                      })),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
    ];

    if (searching) {
      final hits = [...list, ...doneList.where((d) => !list.any((j) => j.id == d.id))]
          .where((j) => matchesSearch(j, summaryOf(j, cached: ref.watch(cachedDetailProvider(j.id)).valueOrNull), _q))
          .toList();
      final dupHits = duplicateTails(hits);
      children.add(hits.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Text('Không có đơn nào khớp "${_q.trim()}"', textAlign: TextAlign.center,
                  style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
            )
          : Column(children: [for (final j in hits) JobCard(job: j, onChanged: _refresh, fullCode: dupHits.contains(splitCode(j.code).tail))]));
    } else if (empty) {
      children.add(const _EmptyState());
    } else {
      // Nhiều việc mới: gộp một băng; "Xem" mở việc cần lấy sớm nhất, xong thì băng hiện việc còn lại.
      final news = groups[JobGroup.newJob]!;
      final first = earliestNew(news);
      if (first != null) children.add(_NewJobBanner(key: Key('new-jobs-${first.id}'), job: first, count: news.length, onChanged: _refresh));
      final dup = duplicateTails([...groups[JobGroup.doNow]!, ...groups[JobGroup.waiting]!]);
      for (final (g, title) in [(JobGroup.doNow, 'Cần làm ngay'), (JobGroup.waiting, 'Đang chờ người khác')]) {
        final js = groups[g]!;
        if (js.isEmpty) continue;
        children.add(StepTitle('$title · ${js.length} đơn'));
        for (final j in js) {
          children.add(JobCard(job: j, onChanged: _refresh, fullCode: dup.contains(splitCode(j.code).tail)));
        }
      }
    }
    if (!searching) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            key: const Key('done-today'),
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HistoryScreen(jobs: finished))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              child: Row(children: [
                Expanded(child: Text('Đã xong hôm nay · ${today.length} đơn', style: AppTheme.sora(size: 17))),
                const Icon(Icons.chevron_right, color: AppColors.inkSoft),
              ]),
            ),
          ),
        ),
      ));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: children);
  }
}

/// 20 — chưa có việc.
class _EmptyState extends StatelessWidget {
  const _EmptyState();
  @override
  Widget build(BuildContext context) => Padding(
        key: const Key('jobs-empty'),
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
        child: Column(children: [
          const Icon(Icons.check_circle_outline, size: 88, color: AppColors.muted),
          const SizedBox(height: 16),
          Text('Hiện chưa có việc', style: AppTheme.sora(size: 22)),
          const SizedBox(height: 10),
          Text('Có việc mới, điện thoại sẽ báo. Bạn không cần mở ứng dụng để canh.', textAlign: TextAlign.center,
              style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
        ]),
      );
}

/// Băng xanh đầu danh sách: việc mới chờ nhận.
class _NewJobBanner extends ConsumerStatefulWidget {
  const _NewJobBanner({super.key, required this.job, required this.count, required this.onChanged});
  final Job job;
  final int count;
  final Future<void> Function() onChanged;
  @override
  ConsumerState<_NewJobBanner> createState() => _NewJobBannerState();
}

class _NewJobBannerState extends ConsumerState<_NewJobBanner> {
  bool _busy = false;
  Job get job => widget.job;

  Future<void> _open() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _go(context, ref, job, 'accept_hn', widget.onChanged);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    final g = summaryOf(job, cached: ref.watch(cachedDetailProvider(job.id)).valueOrNull);
    final t = cardTitle(job, g);
    final d = DateTime.tryParse(job.requestedDate ?? '')?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: AppColors.brand,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: Key('new-job-${job.id}'),
          borderRadius: BorderRadius.circular(18),
          onTap: _busy ? null : _open,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(count == 1 ? 'Việc mới chờ bạn nhận' : '$count việc mới chờ bạn nhận', key: const Key('new-jobs-count'), style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: Colors.white70)),
                  Text([t.head, if (g.weight != null) '${formatQty(g.weight)} kg'].join(' · '),
                      style: AppTheme.sora(size: 18, color: Colors.white)),
                  if (d != null)
                    Text('Lấy hàng ${dayWord(d, DateTime.now())}', style: AppTheme.manrope(size: 15, color: Colors.white70)),
                ]),
              ),
              const SizedBox(width: 12),
              Container(
                constraints: const BoxConstraints(minHeight: kMinTouch, minWidth: 76),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                child: _busy
                    ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : Text('Xem', style: AppTheme.sora(size: 17, color: AppColors.brand)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Mở việc của đơn từ danh sách: tải chi tiết (mất mạng thì bản đã lưu) rồi vào thẳng màn việc.
Future<void> _go(BuildContext context, WidgetRef ref, Job job, String action, Future<void> Function() onChanged) async {
  try {
    final d = await ref.read(detailProvider(job.id).future);
    if (!context.mounted) return;
    // Chọn lại việc theo chi tiết mới nhất: đơn vừa đổi bước, hoặc kho chưa xuất / đang sửa phiếu → mở chi tiết (màn chờ).
    final now = primaryAction(d.job, pendingDiff: d.doc('bbcl', step: 9)?.status == 'pending');
    final a = action == 'accept_hn' && d.driverActions.contains(action) ? action : (now == action ? action : null);
    if (a == null || !canOpen(a)) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: job.id)));
    } else {
      await openAction(context, ref, d, a);
    }
  } on ApiException catch (e) {
    if (context.mounted) await handleRunError(context, e);
  } on Object {
    // Lỗi khác (không phải máy chủ trả lời): vẫn báo, không im lặng.
    TopNotice.show(kNotOpened, color: AppColors.red);
  }
  await onChanged();
}

/// Ô tìm chỉ hiện khi danh sách có từ bấy nhiêu đơn (1.3.0+22).
const kSearchFrom = 6;

/// Không mở được đơn vì lỗi không phải của máy chủ (1.3.0+22).
const kNotOpened = 'Chưa mở được đơn. Kiểm tra mạng rồi bấm lại; vẫn không được thì gọi vận hành XECA';

/// Thẻ một đơn (bản phác 01 / 10).
class JobCard extends ConsumerWidget {
  const JobCard({super.key, required this.job, this.onChanged, this.fullCode = false});
  final Job job;
  /// Hai đơn đang hiện trùng 5 số cuối: hiện mã đầy đủ.
  final bool fullCode;
  final Future<void> Function()? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final cached = ref.watch(cachedDetailProvider(job.id)).valueOrNull;
    final g = summaryOf(job, cached: cached);
    final t = cardTitle(job, g);
    final code = splitCode(job.code);
    final diff = job.actions.contains('confirm_diff_report') && (ref.watch(pendingDiffReportProvider(job.id)).valueOrNull ?? false);
    final action = primaryAction(job, pendingDiff: diff, cached: cached?.job);
    final done = action == null && myPartDone(job);
    Future<void> changed() async => onChanged?.call();
    Future<void> openDetail() async {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: job.id)));
      await changed();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FlowCard(
        key: Key('job-card-${job.id}'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            KindTag(text: kindLabel(job), post: job.leg == 2),
            const Spacer(),
            Flexible(
              child: Text(timeLabel(job, now), textAlign: TextAlign.right,
                  style: AppTheme.manrope(size: 15, weight: FontWeight.w800, color: AppColors.inkSoft)),
            ),
          ]),
          const SizedBox(height: 10),
          Text.rich(TextSpan(children: [
            TextSpan(text: t.head, style: AppTheme.sora(size: 21)),
            if (t.rest != null) TextSpan(text: ' ${t.rest}', style: AppTheme.sora(size: 21, weight: FontWeight.w600, color: AppColors.inkSoft)),
          ])),
          if (g.sizeLine.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(g.sizeLine, style: AppTheme.manrope(size: 18, weight: FontWeight.w800)),
          ],
          const SizedBox(height: 6),
          Text(routeLine(job, g), style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: fullCode ? 'Đơn ${code.head}' : 'Đơn ', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
                TextSpan(text: code.tail, style: AppTheme.sora(size: 19)),
              ]), key: Key('card-code-${job.id}')),
            ),
            TextButton(
              key: Key('view-${job.id}'),
              style: TextButton.styleFrom(minimumSize: const Size(kMinTouch * 2, kMinTouch)),
              onPressed: openDetail,
              child: Text('Xem đơn', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.brand)),
            ),
          ]),
          const SizedBox(height: 8),
          if (action != null)
            LockButton(
              key: Key('card-action-${job.id}'),
              label: cardButton(action),
              onPressed: () => _go(context, ref, job, action, changed),
            )
          else
            Container(
              constraints: const BoxConstraints(minHeight: kMainButtonHeight),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                  color: done ? AppColors.tintGreen : AppColors.tintAmber, borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(done ? Icons.check : Icons.schedule, color: done ? AppColors.green : const Color(0xFF8A5A00)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(done ? 'Bạn đã xong phần việc' : waitingChip(job, cached: cached?.job), key: Key('waiting-${job.id}'),
                      style: AppTheme.manrope(size: 17, weight: FontWeight.w800, color: done ? const Color(0xFF16794A) : const Color(0xFF7A4A00))),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// 19 — đơn đã xong, gom theo ngày; bấm vào để xem lại (chỉ xem).
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key, required this.jobs});
  final List<Job> jobs;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final sorted = [...jobs]..sort((a, b) => (doneAt(b) ?? DateTime(0)).compareTo(doneAt(a) ?? DateTime(0)));
    final byDay = <String, List<Job>>{};
    for (final j in sorted) {
      final t = doneAt(j);
      final key = t == null ? 'Không rõ ngày' : _cap(dayWord(t, now));
      byDay.putIfAbsent(key, () => []).add(j);
    }
    final hm = DateFormat('HH:mm');
    return Scaffold(
      appBar: AppBar(title: const BarTitle('Đơn đã xong')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (sorted.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Text('Chưa có đơn nào xong.', textAlign: TextAlign.center, style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
          ),
        for (final e in byDay.entries) ...[
          StepTitle(
              '${e.key} · ${e.value.length} đơn${e.value.every((j) => j.totalWeight != null) ? ' · ${formatQty(e.value.fold<num>(0, (a, j) => a + j.totalWeight!))} kg' : ''}'),
          for (final j in e.value)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: j.id))),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Row(children: [
                      const Icon(Icons.check, color: AppColors.green),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(cardTitle(j, summaryOf(j, cached: ref.watch(cachedDetailProvider(j.id)).valueOrNull)).head,
                              style: AppTheme.sora(size: 17)),
                          Text(
                              [if (j.totalWeight != null) '${formatQty(j.totalWeight)} kg', 'mã đơn ${splitCode(j.code).tail}'].join(' · '),
                              style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: AppColors.inkSoft)),
                        ]),
                      ),
                      if (doneAt(j) != null)
                        Text(hm.format(doneAt(j)!), style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.inkSoft)),
                    ]),
                  ),
                ),
              ),
            ),
        ],
        const SizedBox(height: 4),
        Text('Bấm vào một đơn để xem lại hàng, ảnh đã chụp và tờ khai. Đơn đã xong chỉ xem, không sửa được.',
            style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
      ]),
    );
  }
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Không có mạng: cho biết dữ liệu đang xem được lưu lúc nào (SPEC §4.8).
class _SavedAtLine extends ConsumerWidget {
  const _SavedAtLine();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListenableBuilder(
      listenable: NetMonitor.instance,
      builder: (context, _) {
        if (NetMonitor.instance.isOnline) return const SizedBox.shrink();
        final at = ref.watch(jobsSavedAtProvider('active')).valueOrNull;
        if (at == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('Danh sách đã lưu lúc ${formatDateTime(at.toIso8601String())}',
              style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
        );
      },
    );
  }
}

/// Thao tác bị máy chủ từ chối khi đồng bộ: hiện lý do, tài xế mở đơn làm lại theo trạng thái mới (URD 8.1).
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
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.tintRed, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Việc chưa được ghi nhận (${items.length}) — xem lý do rồi làm lại',
                  style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.red)),
              for (final i in items)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Đơn ${splitCode(i.requestCode).tail} · ${i.title}', style: AppTheme.manrope(size: 16, weight: FontWeight.w700)),
                        Text(i.error ?? '', style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
                      ]),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(kMinTouch * 2, kMinTouch)),
                      onPressed: () async {
                        SyncQueue.instance.dismiss(i);
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: i.requestId)));
                      },
                      child: const Text('Mở đơn'),
                    ),
                  ]),
                ),
            ]),
          ),
        );
      },
    );
  }
}
