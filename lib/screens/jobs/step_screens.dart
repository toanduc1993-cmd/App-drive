import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/action_spec.dart';
import '../../models/job_view.dart';
import '../../models/models.dart';
import '../../models/server_errors.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/action_runner.dart';
import '../../services/api_client.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/account_badge.dart';
import '../../widgets/flow_kit.dart';
import '../../widgets/top_notice.dart';
import 'action_form_screen.dart';
import 'done_screen.dart';
import 'photo_viewer.dart';
import 'urls.dart';

/// Đợt B — các màn không có ô nhập kiểu form: nhận việc (03), tới bến + mã 6 số (07), xác nhận biên bản (08),
/// chở về kho (14), nhận hàng xuất kho gộp hai thao tác (15). Gửi qua [ActionRunner] (hàng đợi: mất mạng vẫn bấm được).

final _hm = DateFormat('HH:mm');

String _account(WidgetRef ref) => TokenStorage.normalize(ref.read(sessionProvider).me?.username ?? '');

/// Lỗi máy chủ ở màn gửi thẳng: "Vì sao / Bạn làm gì"; trả true nếu màn nên đóng.
Future<bool> handleRunError(BuildContext context, ApiException e) async {
  final b = blockedOfCode(e.code) ??
      e.details.map(blockedOfMessage).whereType<Blocked>().firstOrNull ??
      Blocked(e.details.isEmpty ? e.message : e.details.map((m) => serverIssueFor(m, null).message).join('; '),
          'làm theo hướng dẫn ở trên rồi bấm lại; chưa rõ thì gọi điều phối XECA.');
  await showBlocked(context, b);
  if (!context.mounted) return false;
  if (b.then == BlockedThen.toList) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    return true;
  }
  return b.then == BlockedThen.reload;
}

/// Tự tải lại chi tiết đơn định kỳ khi màn đang mở (màn chờ, màn mã bàn giao) — không có nút tải lại.
mixin AutoReload<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Timer? _timer;
  DateTime? reloadedAt;
  static const every = Duration(seconds: 20);
  String get reloadId;

  void startAutoReload() {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) {
      if (!mounted) return;
      ref.invalidate(detailProvider(reloadId));
      setState(() => reloadedAt = DateTime.now());
    });
    reloadedAt = DateTime.now();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

// ── 03 Nhận việc ──────────────────────────────────────────────────────────────

class AcceptScreen extends ConsumerStatefulWidget {
  const AcceptScreen({super.key, required this.detail});
  final RequestDetail detail;
  @override
  ConsumerState<AcceptScreen> createState() => _AcceptScreenState();
}

class _AcceptScreenState extends ConsumerState<AcceptScreen> {
  bool _busy = false;

  Future<void> _accept() async {
    setState(() => _busy = true);
    final d = widget.detail;
    try {
      final r = await ActionRunner.run(account: _account(ref), d: d, action: 'accept_hn', title: actionSpecs['accept_hn']!.title);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => DoneScreen(action: 'accept_hn', detail: d, queued: r.result == SubmitResult.queued)),
          result: true);
    } on ApiException catch (e) {
      // Mở khoá nút trước khi hiện khung "Vì sao / Bạn làm gì".
      if (mounted) setState(() => _busy = false);
      if (mounted && await handleRunError(context, e) && mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) TopNotice.show(kNotSent, color: AppColors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline() async {
    final s = actionSpecs['decline_hn'];
    if (s == null) return;
    await pushThenLeave(context, ActionFormScreen(spec: s, detail: widget.detail));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final j = d.job;
    final g = summaryOf(j, cached: d);
    final t = cardTitle(j, g);
    final arrive = DateTime.tryParse(j.hnArriveTime ?? '')?.toLocal();
    return Scaffold(
      appBar: AppBar(title: const BarTitle('Việc mới')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const OfflineStrip(),
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            KindTag(text: kindLabel(j), post: j.leg == 2),
            const SizedBox(height: 8),
            _title(t.head, t.rest),
            const SizedBox(height: 4),
            Text(g.sizeLine, style: AppTheme.manrope(size: 17, weight: FontWeight.w800)),
          ]),
        ),
        const SizedBox(height: 12),
        PlaceBlock(label: 'Lấy hàng ở', name: j.pickup.name, sub: 'Khi kho xuất hàng xong, điện thoại sẽ báo',
            directions: () => openDirections(j.pickup.name, j.pickup.address)),
        const SizedBox(height: 12),
        PlaceBlock(
          label: 'Giao cho',
          name: 'Xe ${partnerName(j)}, ${stationName(j)}',
          sub: arrive == null ? null : 'Có mặt ở bến trước ${_hm.format(arrive)} ${dayWord(arrive, DateTime.now())}',
          directions: () => openDirections(stationName(j)),
        ),
        const SizedBox(height: 12),
        Text('Bạn nhận việc này thì đơn hiện trong "Việc của tôi". Không nhận được thì bấm nút dưới, điều phối sẽ giao người khác.',
            style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
      ]),
      bottomNavigationBar: BottomBar(
        label: 'Nhận việc',
        busy: _busy,
        onPressed: _accept,
        secondary: d.driverActions.contains('decline_hn') ? 'Tôi không nhận được việc này' : null,
        onSecondary: _decline,
      ),
    );
  }
}

Widget _title(String head, String? rest) => Text.rich(TextSpan(children: [
      TextSpan(text: head, style: AppTheme.sora(size: 21)),
      if (rest != null) TextSpan(text: ' $rest', style: AppTheme.sora(size: 21, weight: FontWeight.w600, color: AppColors.inkSoft)),
    ]));

// ── 07 Tới bến, đọc mã ────────────────────────────────────────────────────────

/// Sau "Tôi đã tới bến": mã 6 số để đọc cho tài xế đối tác; tự chuyển "Đã giao" khi bên kia nhận (tự tải lại mỗi 20 giây).
class HandoverScreen extends ConsumerStatefulWidget {
  const HandoverScreen({super.key, required this.requestId, required this.initial, this.sentAt, this.code});
  final String requestId;
  final RequestDetail initial;
  final DateTime? sentAt;
  /// Mã ứng dụng tự sinh (chỉ khi máy chủ chưa có mã — môi trường thử).
  final String? code;
  @override
  ConsumerState<HandoverScreen> createState() => _HandoverScreenState();
}

class _HandoverScreenState extends ConsumerState<HandoverScreen> with AutoReload {
  @override
  String get reloadId => widget.requestId;

  @override
  void initState() {
    super.initState();
    startAutoReload();
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(detailProvider(widget.requestId)).valueOrNull ?? widget.initial;
    final j = d.job;
    final p = partnerName(j);
    final code = d.handoverCode ?? widget.code ?? '';
    final b8 = d.checkpoints.where((c) => c.step == 8).lastOrNull;
    final at = DateTime.tryParse(b8?.time ?? '')?.toLocal() ?? widget.sentAt;
    final b9 = d.checkpoints.where((c) => c.step == 9 && c.action == 'receive_handover').lastOrNull;
    final handed = b9 != null || const ['handed_over', 'in_transit', 'awaiting_stock_in', 'closed'].contains(j.status);
    final pendingDiff = d.doc('bbcl', step: 9)?.status == 'pending';
    // Cùng mốc với danh sách và màn nhận việc: giờ tài xế XECA phải có mặt ở bến; thiếu thì lấy giờ xe Sao Nghệ nhận.
    final pick = DateTime.tryParse(j.hnArriveTime ?? j.pickupTime ?? '')?.toLocal();
    final ps = productsOf(d.lines);
    return Scaffold(
      appBar: AppBar(
        title: BarTitle('Giao cho xe $p'),
        actions: const [Padding(padding: EdgeInsets.only(right: 8), child: Center(child: AccountBadge()))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const OfflineStrip(),
        PlaceBlock(
          label: 'Giao tại',
          name: stationName(j),
          sub: [if ((j.busTrip ?? '').isNotEmpty) j.busTrip!, if (pick != null) 'trước ${_hm.format(pick)} ${dayWord(pick, DateTime.now())}'].join(' · '),
          directions: () => openDirections(stationName(j)),
          callLabel: 'Gọi người nhận tại bến',
          phone: stationPhone(d),
        ),
        if (at != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.check, color: AppColors.green),
            const SizedBox(width: 8),
            Flexible(
              child: Text('Bạn đã báo tới bến lúc ${_hm.format(at)}',
                  style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF16794A))),
            ),
          ]),
        ],
        const SizedBox(height: 10),
        FlowCard(
          child: Column(children: [
            GoodsRow(name: 'Hàng giao', qty: j.totalWeight == null ? '' : '${formatQty(j.totalWeight)} kg', bold: true),
            for (final pr in ps) GoodsRow(name: pr.name, qty: qtyUnit(pr.qty, pr.unit)),
          ]),
        ),
        const SizedBox(height: 12),
        if (!handed) ...[
          FlowCard(
            border: AppColors.brand,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Đọc mã này cho tài xế $p', style: AppTheme.sora(size: 18)),
              const SizedBox(height: 12),
              CodeBoxes(key: const Key('handover-code'), code: code),
              const SizedBox(height: 10),
              Text('Họ đếm hàng rồi gõ mã này vào máy của họ. Mã vẫn hiện khi mất mạng.', style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
            ]),
          ),
          const SizedBox(height: 12),
          FlowCard(
            color: AppColors.tintAmber,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.schedule, color: Color(0xFF8A5A00)),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Đang chờ tài xế $p gõ mã. Họ gõ xong, màn này tự báo "Đã giao".',
                    style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF7A4A00))),
              ),
            ]),
          ),
        ] else
          FlowCard(
            key: const Key('handed-over'),
            color: AppColors.tintGreen,
            child: Row(children: [
              const Icon(Icons.check_circle, color: AppColors.green, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    'Đã giao cho tài xế $p${b9?.time == null ? '' : ' lúc ${_hm.format(DateTime.parse(b9!.time!).toLocal())}'}',
                    style: AppTheme.sora(size: 18)),
              ),
            ]),
          ),
      ]),
      bottomNavigationBar: BottomBar(
        label: handed && !pendingDiff ? 'Về danh sách việc' : (pendingDiff ? 'Xem biên bản chênh lệch' : 'Về danh sách việc'),
        status: handed ? null : 'Bạn không phải bấm gì thêm',
        onPressed: pendingDiff
            ? () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => DiffConfirmScreen(detail: d)), result: true)
            : () => Navigator.of(context).popUntil((r) => r.isFirst),
      ),
    );
  }
}

// ── 08 Xác nhận biên bản chênh lệch ───────────────────────────────────────────

class DiffConfirmScreen extends ConsumerStatefulWidget {
  const DiffConfirmScreen({super.key, required this.detail});
  final RequestDetail detail;
  @override
  ConsumerState<DiffConfirmScreen> createState() => _DiffConfirmScreenState();
}

class _DiffConfirmScreenState extends ConsumerState<DiffConfirmScreen> {
  bool _busy = false;

  Future<void> _confirm() async {
    final d = widget.detail;
    setState(() => _busy = true);
    try {
      final r = await ActionRunner.run(account: _account(ref), d: d, action: 'confirm_diff_report', title: actionSpecs['confirm_diff_report']!.title);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => DoneScreen(action: 'confirm_diff_report', detail: d, queued: r.result == SubmitResult.queued)),
          result: true);
    } on ApiException catch (e) {
      // Mở khoá nút trước khi hiện khung "Vì sao / Bạn làm gì".
      if (mounted) setState(() => _busy = false);
      if (mounted && await handleRunError(context, e) && mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) TopNotice.show(kNotSent, color: AppColors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final p = partnerName(d.job);
    final at7 = d.qtyAtStep(7), at9 = d.qtyAtStep(9);
    final b9 = d.checkpoints.where((c) => c.step == 9 && c.action == 'receive_handover').lastOrNull;
    final reasons = {for (final l in b9?.lines ?? const <CheckpointLine>[]) l.requestLine: l.reason};
    num total = 0;
    String? unit;
    final rows = <Widget>[];
    for (final l in d.lines) {
      final mine = at7[l.id] ?? l.qty, theirs = at9[l.id] ?? mine;
      final name = lineName(d, l);
      if (theirs == mine) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 10),
          child: FlowCard(
            child: Row(children: [
              const Icon(Icons.check, color: AppColors.green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: AppTheme.manrope(size: 16)),
                  Text('Đủ ${qtyUnit(mine, l.unit)}', style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
                ]),
              ),
            ]),
          ),
        ));
        continue;
      }
      total += (mine - theirs).abs();
      unit ??= l.unit;
      rows.insert(0, Padding(
        padding: const EdgeInsets.only(top: 10),
        child: FlowCard(
          border: AppColors.amber,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(name, style: AppTheme.sora(size: 17)),
            const SizedBox(height: 6),
            GoodsRow(name: 'Bạn nhận ở kho', qty: qtyUnit(mine, l.unit)),
            GoodsRow(name: 'Bên nhận đếm ở bến', qty: qtyUnit(theirs, l.unit)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
              child: Text(
                  'Lệch ${qtyUnit((mine - theirs).abs(), l.unit)}${(reasons[l.id] ?? '').isEmpty ? '' : ' · bên nhận ghi: ${reasons[l.id]}'}',
                  style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF7A4A00))),
            ),
          ]),
        ),
      ));
    }
    final photos = b9?.photos ?? const <Photo>[];
    return Scaffold(
      appBar: AppBar(title: const BarTitle('Bên nhận đếm khác số')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const OfflineStrip(),
        Text('Tài xế $p đếm tại bến được ít hơn số bạn nhận ở kho. Hai bên đếm lại cùng nhau rồi mới xác nhận.',
            style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
        ...rows,
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 10),
          SmallAction(
            icon: Icons.photo_outlined,
            label: 'Xem ${photos.length} ảnh bên nhận chụp',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PhotoViewer(url: absoluteUrl(photos.first.url), title: 'Ảnh bên nhận chụp'))),
          ),
        ],
        const SizedBox(height: 12),
        Text('Bạn xác nhận thì biên bản ghi nhận lệch ở chặng của bạn. Chưa đồng ý thì gọi điều phối trước khi bấm.',
            style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
      ]),
      bottomNavigationBar: BottomBar(
        label: total > 0 ? 'Đúng, tôi xác nhận lệch ${qtyUnit(total, unit)}' : 'Đúng, tôi xác nhận biên bản',
        busy: _busy,
        onPressed: _confirm,
      ),
    );
  }
}

// ── 14 Chở về kho / 15 Nhận hàng xuất kho: gộp hai thao tác ──────────────────

/// Gửi lần lượt hai thao tác: thao tác sau chỉ gửi khi thao tác trước được ghi nhận (hàng đợi giữ đúng thứ tự).
/// Thao tác trước đã làm rồi (vd đã nhận phiếu, máy chủ từ chối lần nhận hàng) thì chỉ gửi thao tác sau.
Future<SubmitResult> runChain(WidgetRef ref, RequestDetail d, List<({String action, Map<String, dynamic> input})> steps) async {
  String? prev;
  var queued = false;
  for (final s in steps) {
    final r = await ActionRunner.run(
      account: _account(ref), d: d, action: s.action, title: actionSpecs[s.action]?.title ?? s.action, input: s.input,
      dependsOn: prev, withVersion: prev == null,
    );
    queued = queued || r.result == SubmitResult.queued;
    prev = r.opId;
  }
  return queued ? SubmitResult.queued : SubmitResult.sent;
}

/// 14 — chở về kho: một nút "Đã về tới kho, báo kho nhập hàng". Máy chủ chưa tự ghi bước 10 thì ứng dụng gửi "bắt đầu chở"
/// rồi "yêu cầu nhập kho" nối nhau.
class TransitScreen extends ConsumerStatefulWidget {
  const TransitScreen({super.key, required this.detail});
  final RequestDetail detail;
  @override
  ConsumerState<TransitScreen> createState() => _TransitScreenState();
}

class _TransitScreenState extends ConsumerState<TransitScreen> {
  bool _busy = false;

  Future<void> _arrived() async {
    final d = widget.detail;
    setState(() => _busy = true);
    try {
      final r = await runChain(ref, d, [
        if (d.driverActions.contains('start_transit')) (action: 'start_transit', input: const <String, dynamic>{}),
        (action: 'request_stock_in', input: const <String, dynamic>{}),
      ]);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => DoneScreen(action: 'request_stock_in', detail: d, queued: r == SubmitResult.queued)),
          result: true);
    } on ApiException catch (e) {
      // Mở khoá nút trước khi hiện khung "Vì sao / Bạn làm gì".
      if (mounted) setState(() => _busy = false);
      if (!mounted) return;
      // Máy chủ đòi lý do vì vị trí → mở phần lý do (bước 10 nếu đã gửi thì đã được ghi nhận).
      final reason = e.details.map((m) => serverIssueFor(m, d)).where((i) => i.field == F.reason).toList();
      if (reason.isNotEmpty && actionSpecs['request_stock_in'] != null) {
        // Bước 10 vừa gửi được thì đơn đã đổi phiên bản: tải lại chi tiết, kẻo gửi lại bị "đơn vừa thay đổi".
        var fresh = d;
        try {
          fresh = await ref.refresh(detailProvider(d.job.id).future);
        } on Object {
          // Không tải được thì dùng bản đang có; máy chủ vẫn kiểm lúc gửi lại.
        }
        if (!mounted) return;
        await pushThenLeave(context, ActionFormScreen(spec: actionSpecs['request_stock_in']!, detail: fresh, initialIssues: reason));
        return;
      }
      if (await handleRunError(context, e) && mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) TopNotice.show(kNotSent, color: AppColors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final j = d.job;
    final g = summaryOf(j, cached: d);
    final t = cardTitle(j, g);
    final b9 = d.checkpoints.where((c) => c.step == 9 && c.action == 'receive_handover').lastOrNull;
    final at = DateTime.tryParse(b9?.time ?? '')?.toLocal();
    return Scaffold(
      appBar: AppBar(title: Text('Mã đơn ${j.code}', style: AppTheme.manrope(size: 16, weight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const OfflineStrip(),
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            KindTag(text: kindLabel(j), post: false),
            const SizedBox(height: 8),
            _title(t.head, t.rest),
            Text(g.sizeLine, style: AppTheme.manrope(size: 17, weight: FontWeight.w800)),
          ]),
        ),
        if (at != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.check, color: AppColors.green),
            const SizedBox(width: 8),
            Flexible(
              child: Text('Bạn đã nhận hàng ở bến lúc ${_hm.format(at)}',
                  style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF16794A))),
            ),
          ]),
        ],
        const SizedBox(height: 10),
        PlaceBlock(label: 'Chở về', name: [j.drop.name, if ((j.drop.address ?? '').isNotEmpty) j.drop.address!].join(', '),
            sub: 'Thủ kho nhận và nhập kho', directions: () => openDirections(j.drop.name, j.drop.address)),
        const SizedBox(height: 12),
        Text('Về tới kho thì bấm nút dưới. Kho đếm và nhập hàng là xong việc của bạn với đơn này.',
            style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
      ]),
      bottomNavigationBar: BottomBar(label: 'Đã về tới kho, báo kho nhập hàng', busy: _busy, onPressed: _arrived),
    );
  }
}

/// 15 — nhận phiếu xuất kho và nhận hàng trên một màn; ứng dụng gửi `receive_px` rồi `ship`.
class ShipOutScreen extends ConsumerStatefulWidget {
  const ShipOutScreen({super.key, required this.detail});
  final RequestDetail detail;
  @override
  ConsumerState<ShipOutScreen> createState() => _ShipOutScreenState();
}

class _ShipOutScreenState extends ConsumerState<ShipOutScreen> {
  bool _busy = false;
  bool _slip = false;
  bool _match = false;
  bool _tried = false;
  final _slipKey = GlobalKey(), _matchKey = GlobalKey();

  RequestDetail get d => widget.detail;
  /// Đã nhận phiếu ở lần trước (máy chủ từ chối phần nhận hàng): chỉ còn việc so hàng.
  bool get _slipDone => d.doc('px')?.status == 'received_by_driver';

  List<String> get _missing => [if (!_slipDone && !_slip) 'nhận đủ 3 liên phiếu', if (!_match) 'so hàng với phiếu'];

  Future<void> _submit() async {
    if (_missing.isNotEmpty) {
      setState(() => _tried = true);
      final c = (!_slipDone && !_slip ? _slipKey : _matchKey).currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.1);
      return;
    }
    setState(() => _busy = true);
    try {
      final ref0 = referenceQty(actionSpecs['ship']!, d);
      final r = await runChain(ref, d, [
        if (!_slipDone) (action: 'receive_px', input: <String, dynamic>{if (d.doc('px') != null) 'px_no': d.doc('px')!.no}),
        (action: 'ship', input: <String, dynamic>{'lines': [for (final l in d.lines) {'request_line': l.id, 'qty': ref0[l.id]}]}),
      ]);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => DoneScreen(action: 'ship', detail: d, queued: r == SubmitResult.queued)), result: true);
    } on ApiException catch (e) {
      // Mở khoá nút trước khi hiện khung "Vì sao / Bạn làm gì".
      if (mounted) setState(() => _busy = false);
      if (mounted && await handleRunError(context, e) && mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) TopNotice.show(kNotSent, color: AppColors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = d.job;
    final g = summaryOf(j, cached: d);
    final px = d.doc('px');
    final missing = _missing;
    return Scaffold(
      appBar: AppBar(
        title: const BarTitle('Nhận hàng xuất kho'),
        actions: const [Padding(padding: EdgeInsets.only(right: 8), child: Center(child: AccountBadge()))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const OfflineStrip(),
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const KindTag(text: 'Đi bưu điện', post: true),
            const SizedBox(height: 8),
            Text(j.drop.name, style: AppTheme.sora(size: 21)),
            Text(g.sizeLine, style: AppTheme.manrope(size: 17, weight: FontWeight.w800)),
          ]),
        ),
        const StepTitle('1. Nhận 3 liên phiếu xuất kho'),
        KeyedSubtree(
          key: _slipKey,
          child: ChoiceTile(
            key: const Key('btn-slip'),
            title: 'Đã nhận đủ 3 liên',
            subtitle: px == null ? 'So với phiếu giấy' : 'Số phiếu ${px.no}, so với phiếu giấy',
            icon: Icons.check_circle_outline,
            iconColor: AppColors.green,
            selected: _slipDone || _slip,
            error: _tried && !_slipDone && !_slip,
            onTap: _slipDone ? () {} : () => setState(() => _slip = !_slip),
          ),
        ),
        const StepTitle('2. So hàng với phiếu'),
        FlowCard(
          child: Column(children: [
            for (final l in d.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(lineName(d, l), style: AppTheme.manrope(size: 16, weight: FontWeight.w600)),
                      Text([if (l.lot != null) 'Lô ${l.lot}', if (l.expiredDate != null) 'hạn dùng ${formatDate(l.expiredDate)}'].join(' · '),
                          style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
                    ]),
                  ),
                  Text(qtyUnit(l.qty, l.unit), style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: _matchKey,
          child: ChoiceTile(
            key: const Key('btn-match'),
            title: 'Đúng lô, đúng số',
            subtitle: 'Hàng trên xe khớp với phiếu',
            icon: Icons.check_circle_outline,
            iconColor: AppColors.green,
            selected: _match,
            error: _tried && !_match,
            onTap: () => setState(() => _match = !_match),
          ),
        ),
        const SizedBox(height: 12),
        FlowCard(
          color: AppColors.tintAmber,
          child: Text.rich(TextSpan(children: [
            TextSpan(text: 'Sai lô hoặc sai số thì đừng xác nhận. ', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF7A4A00))),
            TextSpan(text: 'Gọi kho đổi lại hàng hoặc sửa phiếu trước.', style: AppTheme.manrope(size: 16, color: const Color(0xFF7A4A00))),
          ])),
        ),
      ]),
      bottomNavigationBar: BottomBar(
        label: 'Xác nhận đã nhận hàng',
        busy: _busy,
        onPressed: _submit,
        status: missing.isEmpty ? null : (missing.length == 1 ? 'Còn 1 việc: ${missing.first}' : 'Còn ${missing.length} việc ở trên'),
        missing: _tried && missing.isNotEmpty ? 'Còn thiếu ${missing.length} việc: ${missing.join('; ')}.' : null,
      ),
    );
  }
}
