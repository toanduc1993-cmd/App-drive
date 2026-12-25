import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_config.dart';
import '../../models/action_spec.dart';
import '../../models/job_view.dart';
import '../../models/labels.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/session_manager.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/error_view.dart';
import '../../widgets/flow_kit.dart';
import '../../models/server_errors.dart';
import '../../services/api_client.dart';
import '../../widgets/top_notice.dart';
import 'open_action.dart';
import 'photo_viewer.dart';
import 'step_screens.dart';
import 'urls.dart';
export 'urls.dart' show absoluteUrl;

final _hm = DateFormat('HH:mm');

/// Chi tiết đơn (đợt B, bản phác 02 và 09): tóm tắt, một dòng tiến độ việc của mình, nơi lấy / nơi giao có chỉ đường và gọi,
/// hàng mỗi mặt hàng một dòng (bấm mới mở các lô), "Xem tờ khai điện tử". Bỏ nhật ký các bước.
/// Chưa tới lượt (09): nói đang chờ ai, sau đó mình làm gì; tự tải lại mỗi 20 giây, không có nút tải lại.
/// [autoOpen]: mở từ thông báo đẩy — tải xong thì vào thẳng màn việc cần làm (quay lại là về chi tiết).
class JobDetailScreen extends ConsumerStatefulWidget {
  const JobDetailScreen({super.key, required this.requestId, this.autoOpen = false});
  final String requestId;
  final bool autoOpen;

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> with RouteAware, WidgetsBindingObserver {
  String get requestId => widget.requestId;
  ModalRoute<void>? _route;
  Timer? _timer;
  DateTime? _reloadedAt;
  bool _autoOpened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _tick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _route) {
      _route = route;
      SessionManager.routeObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    SessionManager.routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Chỉ tự tải lại khi màn này đang hiện và chưa tới lượt mình (màn chờ).
  void _tick() {
    if (!mounted || !(_route?.isCurrent ?? true)) return;
    final d = ref.read(detailProvider(requestId)).valueOrNull;
    if (d == null || _action(d) != null) return;
    _reload();
  }

  void _reload() {
    ref.invalidate(detailProvider(requestId));
    setState(() => _reloadedAt = DateTime.now());
  }

  @override
  void didPopNext() => _reload();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (_route?.isCurrent ?? true)) _reload();
  }

  String? _action(RequestDetail d) =>
      primaryAction(d.job, pendingDiff: d.doc('bbcl', step: 9)?.status == 'pending');

  void _maybeAutoOpen(RequestDetail d) {
    if (!widget.autoOpen || _autoOpened) return;
    _autoOpened = true;
    final a = _action(d);
    // "Tôi đã tới bến" gửi thẳng — không tự gửi từ thông báo, để tài xế tự bấm khi đã tới.
    if (a == null || a == 'request_handover' || !canOpen(a)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openAction(context, ref, d, a);
    });
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(detailProvider(requestId));
    final d = detail.valueOrNull;
    if (d != null) _maybeAutoOpen(d);
    final code = d == null ? null : splitCode(d.job.code);
    return Scaffold(
      appBar: AppBar(
        title: code == null
            ? const BarTitle('Chi tiết đơn')
            : Text.rich(TextSpan(children: [
                TextSpan(text: 'Mã đơn ${code.head}', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
                TextSpan(text: code.tail, style: AppTheme.sora(size: 19)),
              ])),
      ),
      body: detail.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(message: '$e', onRetry: () async => _reload()),
        data: (d) => _body(d),
      ),
      bottomNavigationBar: d == null ? null : _bottom(d),
    );
  }

  Widget _body(RequestDetail d) {
    final j = d.job;
    final action = _action(d);
    final done = action == null && myPartDone(j);
    final g = summaryOf(j, cached: d);
    final t = cardTitle(j, g);
    final prog = progressOf(j);
    final atStation = action == null && showingHandoverCode(j);
    final waiting = action == null && !done && !atStation;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      const OfflineStrip(),
      if (visibleActions(d).isEmpty && AppConfig.instance.multiAccountEnabled) _SwitchHint(requestId: requestId),
      _PendingSync(requestId: requestId),
      FlowCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: Alignment.centerLeft, child: KindTag(text: kindLabel(j), post: j.leg == 2)),
          const SizedBox(height: 10),
          Text.rich(TextSpan(children: [
            TextSpan(text: t.head, style: AppTheme.sora(size: 22)),
            if (t.rest != null) TextSpan(text: ' ${t.rest}', style: AppTheme.sora(size: 22, weight: FontWeight.w600, color: AppColors.inkSoft)),
          ])),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _Tile(big: g.weight == null ? '—' : '${formatQty(g.weight)} kg', small: 'Khối lượng')),
            const SizedBox(width: 12),
            Expanded(
              child: g.packs != null
                  ? _Tile(big: '${g.packs} kiện', small: '${g.count} mặt hàng')
                  : _Tile(big: '${productsOf(d.lines).length} mặt hàng', small: 'Xem ở dưới'),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      if (atStation)
        FlowCard(
          key: const Key('at-station'),
          color: AppColors.tintBlue,
          child: Row(children: [
            const Icon(Icons.pin_outlined, color: AppColors.brand, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Bạn đã báo tới bến. Đọc mã 6 số cho tài xế ${partnerName(j)}; họ gõ xong thì đơn tự chuyển.',
                  style: AppTheme.sora(size: 17)),
            ),
          ]),
        )
      else if (waiting) ...[
        _WaitingCard(j: j),
        const SizedBox(height: 12),
        _NextTasks(j: j),
      ] else if (done)
        FlowCard(
          key: const Key('my-part-done'),
          color: AppColors.tintGreen,
          child: Row(children: [
            const Icon(Icons.check_circle, color: AppColors.green, size: 28),
            const SizedBox(width: 12),
            Expanded(child: Text(prog.now, style: AppTheme.sora(size: 17))),
          ]),
        )
      else
        FlowCard(
          key: const Key('progress'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              for (var i = 0; i < prog.total; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 9,
                    decoration: BoxDecoration(color: i <= prog.index ? AppColors.brand : AppColors.line, borderRadius: BorderRadius.circular(6)),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 12),
            Text(prog.now, style: AppTheme.sora(size: 17)),
            if (prog.next != null) Text(prog.next!, style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
          ]),
        ),
      const SizedBox(height: 12),
      if (!waiting) ..._places(d),
      _Goods(d: d),
      if (d.doc('tokhai') != null) ...[
        const SizedBox(height: 12),
        _LinkRow(
          key: const Key('open-tokhai'),
          text: 'Xem tờ khai điện tử',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TokhaiScreen(d: d))),
        ),
      ],
      _Photos(d: d),
      if (waiting)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text('Tự cập nhật lúc ${_hm.format(_reloadedAt ?? DateTime.now())}', key: const Key('auto-updated'),
              textAlign: TextAlign.center, style: AppTheme.manrope(size: 16, weight: FontWeight.w700, color: AppColors.inkSoft)),
        ),
    ]);
  }

  List<Widget> _places(RequestDetail d) {
    final j = d.job;
    final p = partnerName(j);
    final now = DateTime.now();
    final arrive = DateTime.tryParse(j.hnArriveTime ?? '')?.toLocal();
    final pick = DateTime.tryParse(j.pickupTime ?? '')?.toLocal();
    final c = d.counterpart;
    final blocks = <Widget>[];
    if (j.leg == 2) {
      blocks.add(PlaceBlock(label: 'Lấy hàng ở', name: j.pickup.name, sub: j.pickup.address,
          directions: () => openDirections(j.pickup.name, j.pickup.address), callLabel: 'Gọi kho', phone: j.pickup.contactPhone));
      blocks.add(PlaceBlock(label: 'Giao cho', name: postName(j.drop), sub: j.drop.address,
          directions: () => openDirections(j.drop.name, j.drop.address), callLabel: 'Gọi bưu điện', phone: j.drop.contactPhone));
    } else if (j.iAmXeca && !j.iAmPartner) {
      blocks.add(PlaceBlock(label: 'Lấy hàng ở', name: j.pickup.name, sub: j.pickup.address,
          directions: () => openDirections(j.pickup.name, j.pickup.address), callLabel: 'Gọi thủ kho', phone: j.pickup.contactPhone));
      blocks.add(PlaceBlock(
        label: arrive == null ? 'Giao cho' : 'Giao cho · trước ${_hm.format(arrive)} ${dayWord(arrive, now)}',
        name: 'Xe $p, ${stationName(j)}',
        sub: (c?.name ?? '').isEmpty ? 'Tài xế $p nhận tại bến' : 'Người nhận: ${c!.name}',
        directions: () => openDirections(stationName(j)),
        callLabel: 'Gọi người nhận',
        phone: c?.phone,
      ));
      if (c != null && c.changedAt != null) blocks.add(_ReceiverChanged(requestId: requestId, at: c.changedAt!));
    } else {
      blocks.add(PlaceBlock(
        label: pick == null ? 'Nhận hàng ở' : 'Nhận hàng ở · ${_hm.format(pick)} ${dayWord(pick, now)}',
        name: stationName(j),
        sub: [if ((j.busTrip ?? '').isNotEmpty) 'Chuyến ${j.busTrip}', 'Tài xế XECA giao tại bến'].join(' · '),
        directions: () => openDirections(stationName(j)),
      ));
      blocks.add(PlaceBlock(label: 'Chở về', name: j.drop.name, sub: j.drop.address,
          directions: () => openDirections(j.drop.name, j.drop.address), callLabel: 'Gọi kho', phone: j.drop.contactPhone));
    }
    return [for (final b in blocks) Padding(padding: const EdgeInsets.only(bottom: 12), child: b)];
  }

  Widget? _bottom(RequestDetail d) {
    final a = _action(d);
    if (a == null && showingHandoverCode(d.job)) {
      return BottomBar(
        key: const Key('btn-show-code'),
        label: 'Xem mã giao hàng',
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HandoverScreen(requestId: d.job.id, initial: d))),
      );
    }
    if (a == null) {
      final phone = d.job.leg == 1 && d.job.iAmXeca ? d.job.pickup.contactPhone : null;
      if ((phone ?? '').isEmpty) return null;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SmallAction(icon: Icons.call_outlined, label: 'Gọi ${d.job.pickup.name}', onTap: () => callPhone(phone!)),
        ),
      );
    }
    if (!canOpen(a)) return null;
    return BottomBar(label: cardButton(a), busy: _acting, onPressed: () => _act(d, a));
  }

  /// Nút ở chi tiết đơn (1.3.0+22): khoá ngay khi bấm, hiện vòng quay, xong mới mở lại; lỗi nào cũng báo ra.
  bool _acting = false;
  Future<void> _act(RequestDetail d, String a) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      await openAction(context, ref, d, a);
    } on ApiException catch (e) {
      if (mounted) await handleRunError(context, e);
    } on Object {
      TopNotice.show(kNotSent, color: AppColors.red);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.big, required this.small});
  final String big;
  final String small;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: AppColors.tintBlue, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(big, style: AppTheme.sora(size: 20)),
          Text(small, style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
        ]),
      );
}

/// 09 — "Chưa tới lượt bạn".
class _WaitingCard extends StatelessWidget {
  const _WaitingCard({required this.j});
  final Job j;
  @override
  Widget build(BuildContext context) {
    final w = waitingOf(j);
    const ink = Color(0xFF7A4A00);
    return FlowCard(
      key: const Key('waiting-card'),
      color: AppColors.tintAmber,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.schedule, color: ink, size: 28),
          const SizedBox(width: 10),
          Flexible(child: Text('Chưa tới lượt bạn', style: AppTheme.sora(size: 19, color: ink))),
        ]),
        const SizedBox(height: 8),
        Text.rich(TextSpan(style: AppTheme.manrope(size: 16, color: ink), children: [
          const TextSpan(text: 'Đang chờ '),
          TextSpan(text: w.who, style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: ink)),
          const TextSpan(text: '. '),
          if (w.next != null) ...[
            const TextSpan(text: 'Xong việc đó, điện thoại sẽ báo và màn này hiện nút '),
            TextSpan(text: w.next, style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: ink)),
            const TextSpan(text: '. '),
          ],
          const TextSpan(text: 'Bạn chưa cần làm gì.'),
        ])),
      ]),
    );
  }
}

class _NextTasks extends StatelessWidget {
  const _NextTasks({required this.j});
  final Job j;
  @override
  Widget build(BuildContext context) {
    final tasks = myTasks(j);
    final from = myTaskIndex(j).clamp(0, tasks.length);
    final rest = tasks.sublist(from);
    if (rest.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FlowCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sau đó bạn làm ${rest.length} việc', style: AppTheme.sora(size: 17)),
          const SizedBox(height: 6),
          for (final (i, t) in rest.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${i + 1}. ${t[0].toUpperCase()}${t.substring(1)}', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
            ),
        ]),
      ),
    );
  }
}

/// Hàng trong đơn: mỗi mặt hàng một dòng, bấm mới mở các lô; dòng tổng không cộng lẫn đơn vị.
class _Goods extends StatefulWidget {
  const _Goods({required this.d});
  final RequestDetail d;
  @override
  State<_Goods> createState() => _GoodsState();
}

class _GoodsState extends State<_Goods> {
  final Set<String> _open = {};
  @override
  Widget build(BuildContext context) {
    final ps = productsOf(widget.d.lines);
    final w = widget.d.job.totalWeight;
    return FlowCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Hàng trong đơn', style: AppTheme.sora(size: 17)),
        const SizedBox(height: 4),
        for (final p in ps) ...[
          InkWell(
            key: Key('product-${p.code}'),
            onTap: p.lots.length > 1 || p.lots.first.lot != null
                ? () => setState(() => _open.contains(p.code) ? _open.remove(p.code) : _open.add(p.code))
                : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinTouch),
              child: Row(children: [
                Expanded(child: Text(p.name, style: AppTheme.manrope(size: 16))),
                const SizedBox(width: 10),
                Text(qtyUnit(p.qty, p.unit), style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
                if (p.lots.length > 1 || p.lots.first.lot != null)
                  Icon(_open.contains(p.code) ? Icons.expand_less : Icons.chevron_right, color: AppColors.inkSoft),
              ]),
            ),
          ),
          if (_open.contains(p.code))
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: AppColors.tintBlue, borderRadius: BorderRadius.circular(12)),
              child: Column(children: [
                for (final (i, l) in p.lots.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Lô ${i + 1}', style: AppTheme.manrope(size: 16)),
                          if ((l.lot ?? '').isNotEmpty || l.expiredDate != null)
                            Text([if ((l.lot ?? '').isNotEmpty) 'Mã lô ${l.lot}', if (l.expiredDate != null) 'hạn dùng ${formatDate(l.expiredDate)}'].join(' · '),
                                style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
                        ]),
                      ),
                      Text(qtyUnit(l.qty, l.unit), style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
                    ]),
                  ),
              ]),
            ),
        ],
        const Divider(height: 20),
        Row(children: [
          Expanded(child: Text('Tổng ${ps.length} mặt hàng', style: AppTheme.sora(size: 16))),
          if (w != null) Text('${formatQty(w)} kg', style: AppTheme.sora(size: 16)),
        ]),
      ]),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({super.key, required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            child: Row(children: [
              Expanded(child: Text(text, style: AppTheme.sora(size: 17))),
              const Icon(Icons.chevron_right, color: AppColors.inkSoft),
            ]),
          ),
        ),
      );
}

/// Ảnh đã chụp ở đơn (xem lại; đơn đã xong chỉ xem).
class _Photos extends StatelessWidget {
  const _Photos({required this.d});
  final RequestDetail d;
  @override
  Widget build(BuildContext context) {
    final ps = [for (final c in d.checkpoints) ...c.photos.where((p) => p.url.isNotEmpty && p.url != 'null')];
    if (ps.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FlowCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Ảnh đã chụp · ${ps.length}', style: AppTheme.sora(size: 17)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in ps)
              InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => PhotoViewer(url: absoluteUrl(p.url), title: photoKindLabel[p.kind] ?? 'Ảnh'))),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(absoluteUrl(p.url), width: 76, height: 76, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          width: 76, height: 76, color: AppColors.line, child: const Icon(Icons.image_outlined, color: AppColors.inkSoft))),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Tờ khai điện tử: số, trạng thái và danh mục hàng theo lô (dựng từ dữ liệu đơn, xem được khi mất mạng).
class TokhaiScreen extends StatelessWidget {
  const TokhaiScreen({super.key, required this.d});
  final RequestDetail d;
  static const _status = {'issued': 'Đã cấp', 'handed_over': 'Đã bàn giao', 'cancelled': 'Đã huỷ'};
  @override
  Widget build(BuildContext context) {
    final tk = d.doc('tokhai');
    return Scaffold(
      appBar: AppBar(title: const BarTitle('Tờ khai điện tử')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Số ${tk?.no ?? '—'}', style: AppTheme.sora(size: 20)),
            Text(_status[tk?.status] ?? tk?.status ?? '', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
            const SizedBox(height: 6),
            Text('Đơn ${d.job.code}', style: AppTheme.manrope(size: 16)),
            Text('Từ ${d.job.pickup.name} tới ${dropName(d.job)}', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
          ]),
        ),
        const SizedBox(height: 12),
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final l in d.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.productName.isEmpty ? l.productCode : l.productName, style: AppTheme.manrope(size: 16, weight: FontWeight.w700)),
                      Text([if ((l.lot ?? '').isNotEmpty) 'Lô ${l.lot}', if (l.expiredDate != null) 'hạn dùng ${formatDate(l.expiredDate)}',
                        if (l.weight != null) '${formatQty(l.weight)} kg'].join(' · '),
                          style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
                    ]),
                  ),
                  Text(qtyUnit(l.qty, l.unit), style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Thao tác của đơn này đang chờ gửi (SPEC §4.8).
class _PendingSync extends ConsumerWidget {
  const _PendingSync({required this.requestId});
  final String requestId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = TokenStorage.normalize(ref.watch(sessionProvider).me?.username ?? '');
    return ListenableBuilder(
      listenable: SyncQueue.instance,
      builder: (context, _) {
        final items = SyncQueue.instance.pendingFor(account, requestId);
        if (items.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final i in items)
                Text(i.pendingPhotos.isNotEmpty ? 'Đang gửi ảnh ở nền: ${i.title}' : 'Đã bấm, ứng dụng tự gửi khi có mạng: ${i.title}',
                    style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: AppColors.inkSoft)),
            ]),
          ),
        );
      },
    );
  }
}

/// "Chuyển sang X để [thao tác]" khi tài khoản đang dùng hết việc ở đơn này (SPEC §4.6, hai tài khoản trên một máy).
class _SwitchHint extends ConsumerWidget {
  const _SwitchHint({required this.requestId});
  final String requestId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hint = ref.watch(switchSuggestionProvider(requestId)).valueOrNull;
    if (hint == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouch)),
        icon: const Icon(Icons.swap_horiz),
        label: Text('Chuyển sang ${hint.username} để ${hint.actionTitle}'),
        onPressed: () => switchAccountAndGo(context, ref, hint.username, openRequestId: requestId),
      ),
    );
  }
}

/// Người nhận tại bến đổi sau lần xem trước: băng "Người nhận đã thay đổi" (giữ từ 1.1.x).
class _ReceiverChanged extends StatefulWidget {
  const _ReceiverChanged({required this.requestId, required this.at});
  final String requestId;
  final DateTime at;
  @override
  State<_ReceiverChanged> createState() => _ReceiverChangedState();
}

class _ReceiverChangedState extends State<_ReceiverChanged> {
  bool _changed = false;
  String get _key => AppConfig.instance.ns('receiver_seen:${widget.requestId}');

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final p = await SharedPreferences.getInstance();
    final seen = DateTime.tryParse(p.getString(_key) ?? '');
    if (seen == null) {
      await p.setString(_key, widget.at.toIso8601String());
      return;
    }
    if (widget.at.isAfter(seen) && mounted) setState(() => _changed = true);
  }

  Future<void> _ack() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, widget.at.toIso8601String());
    if (mounted) setState(() => _changed = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_changed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(
              child: Text('Người nhận tại bến đã thay đổi', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF7A4A00)))),
          TextButton(style: TextButton.styleFrom(minimumSize: const Size(kMinTouch * 2, kMinTouch)), onPressed: _ack, child: const Text('Đã xem')),
        ]),
      ),
    );
  }
}
