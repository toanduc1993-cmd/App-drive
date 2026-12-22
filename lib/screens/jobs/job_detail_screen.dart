import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../models/action_spec.dart';
import '../../models/labels.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/session_manager.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/account_badge.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';
import 'action_form_screen.dart';
import 'photo_viewer.dart';

/// Chi tiết yêu cầu (SPEC app tài xế §4.3). Nút thao tác lấy từ `driver_actions` server trả về.
///
/// 1.1.2+10: tự tải lại khi quay lại màn này (từ màn nhập, màn xem ảnh, hoặc mở lại ứng dụng) và khi có thông báo đẩy của
/// đúng đơn này (PushListener làm mới `detailProvider`) — tài xế không phải tự kéo để tải lại.
class JobDetailScreen extends ConsumerStatefulWidget {
  const JobDetailScreen({super.key, required this.requestId});
  final String requestId;

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> with RouteAware, WidgetsBindingObserver {
  String get requestId => widget.requestId;
  ModalRoute<void>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    SessionManager.routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Màn phía trên vừa đóng → quay lại màn này.
  @override
  void didPopNext() => ref.invalidate(detailProvider(requestId));

  /// Mở lại ứng dụng khi đang ở màn này.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (_route?.isCurrent ?? true)) ref.invalidate(detailProvider(requestId));
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(detailProvider(requestId));
    Future<void> reload() async => ref.invalidate(detailProvider(requestId));
    return Scaffold(
      appBar: AppBar(
        title: Text(detail.valueOrNull?.job.code ?? 'Chi tiết'),
        actions: const [Padding(padding: EdgeInsets.only(right: 8), child: Center(child: AccountBadge()))],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(message: '$e', onRetry: reload),
        data: (d) => RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            children: [
              if (visibleActions(d).isEmpty && AppConfig.instance.multiAccountEnabled) _SwitchHint(requestId: requestId),
              _PendingSync(requestId: requestId),
              _Header(d: d),
              if (d.job.leg == 1 && d.counterpart != null && !d.counterpart!.isEmpty) ...[
                const SizedBox(height: 12),
                _Counterpart(requestId: requestId, c: d.counterpart!),
              ],
              if (d.documents.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Documents(d: d),
              ],
              if (d.handoverCode != null && d.handoverCode!.isNotEmpty) ...[
                const SizedBox(height: 12),
                _HandoverCode(code: d.handoverCode!),
              ],
              const SizedBox(height: 12),
              _Lines(d: d),
              const SizedBox(height: 12),
              _Timeline(d: d),
            ],
          ),
        ),
      ),
      bottomNavigationBar: detail.valueOrNull == null ? null : _ActionBar(d: detail.value!),
    );
  }
}

/// Thao tác của yêu cầu này đang chờ đồng bộ (SPEC §4.8).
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
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final i in items)
                Text(
                    i.pendingPhotos.isNotEmpty
                        ? 'Đang gửi ảnh ở nền: ${i.title}'
                        : 'Đã bấm, đang chờ gửi: ${i.title}${i.state == 'waiting' ? ' — ${i.error ?? 'chờ gửi'}' : ''}',
                    style: AppTheme.manrope(size: 13.5, weight: FontWeight.w700, color: AppColors.inkSoft)),
            ]),
          ),
        );
      },
    );
  }
}

/// "Chuyển sang X để [thao tác]" khi tài khoản đang dùng hết việc ở yêu cầu này (SPEC §4.6).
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
        icon: const Icon(Icons.swap_horiz),
        label: Text('Chuyển sang ${hint.username} để ${hint.actionTitle}'),
        onPressed: () => switchAccountAndGo(context, ref, hint.username, openRequestId: requestId),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.d});
  final RequestDetail d;

  Future<void> _map(Place p) async {
    final q = p.lat != null && p.lng != null ? '${p.lat},${p.lng}' : Uri.encodeComponent('${p.name} ${p.address ?? ''}');
    await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$q'), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final j = d.job;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Chặng ${j.leg} · ${j.legLabel}', style: AppTheme.manrope(size: 13, color: AppColors.secondary))),
          StatusBadge(text: j.statusText),
        ]),
        const SizedBox(height: 10),
        for (final (label, p) in [('Lấy hàng', j.pickup), ('Giao đến', j.drop)])
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('$label: ${p.name}', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
            subtitle: p.address == null ? null : Text(p.address!),
            trailing: IconButton(icon: const Icon(Icons.map_outlined), onPressed: () => _map(p)),
          ),
        if (j.pickupTime != null) Text('Giờ nhận tại bến: ${formatDateTime(j.pickupTime)}'),
        if (j.hnArriveTime != null) Text('Tài xế XECA có mặt: ${formatDateTime(j.hnArriveTime)}'),
        if ((j.busTrip ?? '').isNotEmpty) Text('Chuyến xe khách: ${j.busTrip}'),
        Text('Ngày yêu cầu: ${formatDate(j.requestedDate)} · ${formatQty(j.totalWeight)} kg'),
      ]),
    );
  }
}

/// Người của đối tác nhận hàng tại bến (YCBS-01 §5.4): gọi điện, chỉ đường; xem được khi ngoại tuyến (chi tiết đã lưu).
/// SĐT chỉ có với tài xế XECA được giao và ẩn khi đơn đã đóng (máy chủ quyết định). Người nhận đổi sau lần xem trước
/// thì hiện băng "Người nhận đã thay đổi".
class _Counterpart extends StatefulWidget {
  const _Counterpart({required this.requestId, required this.c});
  final String requestId;
  final Counterpart c;
  @override
  State<_Counterpart> createState() => _CounterpartState();
}

class _CounterpartState extends State<_Counterpart> {
  bool _changed = false;

  String get _key => AppConfig.instance.ns('receiver_seen:${widget.requestId}');

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final at = widget.c.changedAt;
    if (at == null) return;
    final p = await SharedPreferences.getInstance();
    final seen = DateTime.tryParse(p.getString(_key) ?? '');
    if (seen == null) {
      await p.setString(_key, at.toIso8601String()); // lần xem đầu: chưa có gì để so
      return;
    }
    if (at.isAfter(seen) && mounted) setState(() => _changed = true);
  }

  Future<void> _ack() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, widget.c.changedAt!.toIso8601String());
    if (mounted) setState(() => _changed = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_changed)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Expanded(child: Text('Người nhận đã thay đổi', style: AppTheme.manrope(size: 14, weight: FontWeight.w800, color: AppColors.amber))),
              TextButton(onPressed: _ack, child: const Text('Đã xem')),
            ]),
          ),
        Text('Người nhận tại bến', style: AppTheme.sora(size: 15)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name ?? '—', style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
              if ((c.phone ?? '').isNotEmpty) Text(c.phone!, style: AppTheme.manrope(size: 14)),
              if ((c.time ?? '').isNotEmpty) Text('Hẹn: ${formatDateTime(c.time)}', style: AppTheme.manrope(size: 13)),
              if ((c.note ?? '').isNotEmpty) Text(c.note!, style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
            ]),
          ),
          if ((c.phone ?? '').isNotEmpty)
            IconButton.filledTonal(
              icon: const Icon(Icons.call),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: c.phone!.replaceAll(RegExp(r'[^0-9+]'), ''))),
            ),
        ]),
      ]),
    );
  }
}

/// Chứng từ của đơn: tờ khai (b7, b9), phiếu xuất kho PX (b17–b20), biên bản chênh lệch.
class _Documents extends StatelessWidget {
  const _Documents({required this.d});
  final RequestDetail d;

  static const _status = {
    'issued': 'Đã cấp', 'handed_over': 'Đã bàn giao', 'cancelled': 'Đã huỷ', 'printed': 'Đã in',
    'received_by_driver': 'Tài xế đã nhận', 'two_returned': 'Đã nhận 02 liên', 'copy3_received': 'Đã nhận liên 3',
    'pending': 'Chờ xác nhận', 'confirmed': 'Đã xác nhận',
  };
  static const _kind = {'tokhai': 'Tờ khai điện tử', 'px': 'Phiếu xuất kho', 'bbcl': 'Biên bản chênh lệch'};

  @override
  Widget build(BuildContext context) {
    final docs = [
      for (final k in const ['tokhai', 'px']) d.doc(k),
      d.doc('bbcl', step: 9),
      d.doc('bbcl', step: 12),
    ].whereType<KvDocument>().toList();
    if (docs.isEmpty) return const SizedBox.shrink();
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Chứng từ', style: AppTheme.sora(size: 15)),
        const SizedBox(height: 6),
        for (final doc in docs)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('${_kind[doc.kind] ?? doc.kind} ${doc.no} · ${_status[doc.status] ?? doc.status}',
                style: AppTheme.manrope(size: 14, weight: doc.status == 'pending' ? FontWeight.w800 : FontWeight.w500,
                    color: doc.status == 'pending' ? AppColors.amber : AppColors.ink)),
          ),
      ]),
    );
  }
}

class _HandoverCode extends StatelessWidget {
  const _HandoverCode({required this.code});
  final String code;
  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(children: [
          Text('Mã bàn giao — đọc cho tài xế đối tác', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
          const SizedBox(height: 6),
          Text(code, style: AppTheme.sora(size: 40, color: AppColors.brand).copyWith(letterSpacing: 8)),
        ]),
      );
}

class _Lines extends StatelessWidget {
  const _Lines({required this.d});
  final RequestDetail d;
  @override
  Widget build(BuildContext context) {
    final steps = d.job.leg == 1 ? [7, 9, 12] : [17, 18];
    final at = {for (final s in steps) s: d.qtyAtStep(s)};
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Danh mục hàng', style: AppTheme.sora(size: 15)),
        const SizedBox(height: 8),
        for (final l in d.lines) ...[
          Text('${l.productCode} · ${l.productName}', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
          Text([
            '${d.job.leg == 1 && d.doc('tokhai') != null ? 'Đã xuất' : 'Yêu cầu'}: ${formatQty(l.qty)} ${l.unit ?? ''}',
            if (l.lot != null) 'Lô ${l.lot}${l.expiredDate != null ? ' · HSD ${formatDate(l.expiredDate)}' : ''}',
            for (final s in steps)
              if (at[s]!.containsKey(l.id)) 'Bước $s: ${formatQty(at[s]![l.id])}',
          ].join('  ·  '), style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
          const Divider(),
        ],
      ]),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.d});
  final RequestDetail d;
  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Nhật ký các bước', style: AppTheme.sora(size: 15)),
        const SizedBox(height: 8),
        for (final c in d.checkpoints.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Bước ${c.step} · ${logLabel(c.action)}', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
              Text('${c.actor} · ${formatDateTime(c.time)}${c.lateSync ? ' · gửi trễ do mất mạng' : ''}',
                  style: AppTheme.manrope(size: 12.5, color: AppColors.secondary)),
              if (c.reason != null) Text('Lý do: ${c.reason}', style: AppTheme.manrope(size: 13)),
              if (c.confirmBy != null) Text('Xác nhận bởi: ${c.confirmBy}', style: AppTheme.manrope(size: 13)),
              if (c.photos.isNotEmpty)
                Wrap(spacing: 6, children: [
                  for (final p in c.photos)
                    ActionChip(
                      avatar: const Icon(Icons.image_outlined, size: 16),
                      label: Text(photoKindLabel[p.kind] ?? 'Ảnh'),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PhotoViewer(url: absoluteUrl(p.url), title: photoKindLabel[p.kind] ?? 'Ảnh'))),
                    ),
                ]),
            ]),
          ),
      ]),
    );
  }
}

/// URL ảnh server trả dạng tương đối "/attachments/..." → ghép host của backend.
String absoluteUrl(String url) {
  if (url.startsWith('http')) return url;
  final base = Uri.parse(AppConfig.instance.baseUrl);
  return '${base.scheme}://${base.authority}$url';
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.d});
  final RequestDetail d;

  @override
  Widget build(BuildContext context) {
    final specs = visibleActions(d);
    if (specs.isEmpty) {
      // Chưa tới lượt: nói rõ đang chờ ai làm gì (1.1.2+10).
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.hourglass_empty, size: 18, color: AppColors.secondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(waitingText(d), key: const Key('waiting-text'),
                  style: AppTheme.manrope(size: 14, weight: FontWeight.w700, color: AppColors.inkSoft)),
            ),
          ]),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: [
          for (final s in specs) ...[
            Expanded(
              child: s.danger
                  ? OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                      onPressed: () => _open(context, s),
                      child: Text(s.button))
                  : FilledButton(onPressed: () => _open(context, s), child: Text(s.button)),
            ),
            if (s != specs.last) const SizedBox(width: 10),
          ],
        ]),
      ),
    );
  }

  Future<void> _open(BuildContext context, ActionSpec s) async {
    // Quay lại màn chi tiết thì màn tự tải lại (didPopNext) — không cần tải ở đây.
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ActionFormScreen(spec: s, detail: d)));
  }
}
