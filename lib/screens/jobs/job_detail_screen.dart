import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../models/action_spec.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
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
class JobDetailScreen extends ConsumerWidget {
  const JobDetailScreen({super.key, required this.requestId});
  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
              if (d.driverActions.isEmpty && AppConfig.instance.multiAccountEnabled) _SwitchHint(requestId: requestId),
              _PendingSync(requestId: requestId),
              _Header(d: d),
              // YCBS-03 đợt 3, Gói D: máy chủ có khối người nhận (bật xeca-khovan.receiver.enabled) thì dùng khối này cho mọi chặng;
              // máy chủ chưa bật / bản cũ thì giữ nguyên thẻ "Người nhận tại bến" như 1.2.0 trước đây.
              if (d.receiverBlock != null) ...[
                const SizedBox(height: 12),
                ReceiverCard(requestId: requestId, b: d.receiverBlock!),
              ] else if (d.job.leg == 1 && d.counterpart != null && !d.counterpart!.isEmpty) ...[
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
      bottomNavigationBar: detail.valueOrNull == null ? null : _ActionBar(d: detail.value!, onDone: reload),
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
                Text('Chờ đồng bộ: ${i.title}${i.state == 'waiting' ? ' — ${i.error ?? 'chờ đồng bộ'}' : ''}',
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

/// YCBS-03 đợt 3, Gói D (mục 6.2): khối người nhận và người giao của chặng (máy chủ: lib/receiver.js). Số điện thoại chỉ có khi máy chủ
/// cho xem (tài xế được giao, đơn chưa đóng); đơn đóng thì chi tiết lưu trên máy đã bỏ số (OfflineStore.scrubPhones).
/// Người nhận đổi sau lần xem trước (changed_at mới hơn) thì hiện băng "Người nhận đã thay đổi" đến khi bấm "Đã xem".
class ReceiverCard extends StatefulWidget {
  const ReceiverCard({super.key, required this.requestId, required this.b});
  final String requestId;
  final ReceiverBlock b;
  @override
  State<ReceiverCard> createState() => _ReceiverCardState();
}

class _ReceiverCardState extends State<ReceiverCard> {
  bool _changed = false;

  String get _key => AppConfig.instance.ns('receiver_seen:${widget.requestId}');

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final at = widget.b.changedAt;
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
    await p.setString(_key, widget.b.changedAt!.toIso8601String());
    if (mounted) setState(() => _changed = false);
  }

  Widget _person(ReceiverPerson r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(r.title, style: AppTheme.sora(size: 15)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.name.isEmpty ? '—' : r.name, style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
              if ((r.person ?? '').isNotEmpty) Text('Người nhận: ${r.person}', style: AppTheme.manrope(size: 14)),
              if ((r.phone ?? '').isNotEmpty) Text(r.phone!, style: AppTheme.manrope(size: 14)),
              if ((r.address ?? '').isNotEmpty) Text(r.address!, style: AppTheme.manrope(size: 13)),
              if ((r.time ?? '').isNotEmpty) Text('Hẹn: ${formatDateTime(r.time)}', style: AppTheme.manrope(size: 13)),
              if ((r.note ?? '').isNotEmpty) Text(r.note!, style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
            ]),
          ),
          if ((r.phone ?? '').isNotEmpty)
            IconButton.filledTonal(
              tooltip: 'Gọi',
              icon: const Icon(Icons.call),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: r.phone!.replaceAll(RegExp(r'[^0-9+]'), ''))),
            ),
        ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final b = widget.b;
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
        if (b.missing)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Chưa đủ họ tên và số điện thoại người nhận — báo Vận hành XECA',
                style: AppTheme.manrope(size: 13.5, weight: FontWeight.w700, color: AppColors.amber)),
          ),
        _person(b.receiver),
        if (b.deliverer != null && b.deliverer!.name.isNotEmpty) ...[
          const Divider(height: 20),
          _person(b.deliverer!),
        ],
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
  static const _kind = {'tokhai': 'Tờ khai gửi hàng', 'px': 'Phiếu xuất kho', 'bbcl': 'Biên bản chênh lệch'};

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
        // YCBS-03 Gói C: số kiện lấy từ Lilog; số kiện phải nhận (đếm) = tổng số kiện thực giao (chỉ khi bật số kiện).
        if (d.packs != null) ...[
          const SizedBox(height: 6),
          if (d.packs!.expected != null)
            Text('Số kiện phải nhận: ${d.packs!.expected}',
                style: AppTheme.manrope(size: 14, weight: FontWeight.w700, color: AppColors.brand)),
          Text(
            'Số kiện (Lilog): ${d.packs!.totalText.isEmpty ? '—' : d.packs!.totalText}'
            '${d.packs!.missing.isNotEmpty ? ' · ${d.packs!.missingText}: ${d.packs!.missing.join(', ')}' : ''}',
            style: AppTheme.manrope(size: 13, color: d.packs!.missing.isNotEmpty ? AppColors.red : AppColors.secondary),
          ),
        ],
        const SizedBox(height: 8),
        for (final l in d.lines) ...[
          Text('${l.productCode} · ${l.productName}', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
          Text([
            '${d.job.leg == 1 && d.doc('tokhai') != null ? 'Đã xuất' : 'Yêu cầu'}: ${formatQty(l.qty)} ${l.unit ?? ''}',
            if (d.packs != null && (d.packs!.lines[l.id] ?? '').isNotEmpty) 'Số kiện ${d.packs!.lines[l.id]}',
            if (l.lot != null) 'Lô ${l.lot}${l.expiredDate != null ? ' · HSD ${formatDate(l.expiredDate)}' : ''}',
            for (final s in steps)
              if (at[s]!.containsKey(l.id)) 'B$s: ${formatQty(at[s]![l.id])}',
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
              Text('B${c.step} · ${actionSpecs[c.action]?.title ?? c.action}', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
              Text('${c.actor} · ${formatDateTime(c.time)}${c.lateSync ? ' · đồng bộ trễ' : ''}',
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
  const _ActionBar({required this.d, required this.onDone});
  final RequestDetail d;
  final Future<void> Function() onDone;

  @override
  Widget build(BuildContext context) {
    final specs = d.driverActions.map((a) => actionSpecs[a]).whereType<ActionSpec>().toList();
    if (specs.isEmpty) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Chưa có việc cần làm ở bước này.', textAlign: TextAlign.center,
              style: AppTheme.manrope(color: AppColors.secondary)),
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
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ActionFormScreen(spec: s, detail: d)));
    if (done == true) await onDone();
  }
}
