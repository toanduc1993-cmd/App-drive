import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/action_spec.dart';
import '../../models/count_state.dart';
import '../../models/job_view.dart';
import '../../models/models.dart';
import '../../models/reasons.dart';
import '../../models/server_errors.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/action_runner.dart';
import '../../services/api_client.dart';
import '../../services/count_store.dart';
import '../../services/location_service.dart';
import '../../services/photo_service.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/flow_kit.dart';
import '../../widgets/qty_field.dart';
import '../../widgets/top_notice.dart';
import 'action_form_screen.dart';
import 'done_screen.dart';
import 'step_screens.dart' show handleRunError;

/// Đợt B mục 2b — nhận hàng ở kho (bước 7, bản phác 04 / 04b / 05 / 06b) và tại bến (bước 9, bản phác 12 / 12b):
/// đếm từng mặt hàng, đếm đến đâu lưu đến đó; đếm xong mới hiện phần chụp ảnh, mã 6 số và nút xác nhận.
class CountScreen extends ConsumerStatefulWidget {
  const CountScreen({super.key, required this.step, required this.detail});
  /// 7 = nhận ở kho, 9 = nhận tại bến.
  final int step;
  final RequestDetail detail;
  @override
  ConsumerState<CountScreen> createState() => _CountScreenState();
}

class _CountScreenState extends ConsumerState<CountScreen> {
  CountDraft _draft = const CountDraft();
  Map<String, String> _changed = const {};
  bool _loaded = false;
  bool _busy = false;
  bool _tried = false;
  String _code = '';
  /// Lỗi theo mục: 'photo:goods', 'code' (null = chung).
  Map<String?, String> _errs = const {};
  final Set<String> _uploading = {};
  final _photoKey = GlobalKey(), _codeKey = GlobalKey(), _topKey = GlobalKey();
  double? _lat, _lng;

  RequestDetail get d => widget.detail;
  bool get _atBus => widget.step == 9;
  ActionSpec get _spec => actionSpecs[_atBus ? 'receive_handover' : 'pick_up']!;
  late final Map<String, num> _ref = referenceQty(_spec, d);
  String get _account => TokenStorage.normalize(ref.read(sessionProvider).me?.username ?? '');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => FormFocus.enter(d.job.id));
    unawaited(_load());
    unawaited(LocationService.current().then((p) {
      _lat = p?.lat;
      _lng = p?.lng;
    }));
  }

  Future<void> _load() async {
    final saved = await CountStore.load(_account, d.job.id, widget.step) ?? const CountDraft();
    final units = {for (final l in d.lines) l.id: l.unit};
    final r = reconcile(saved, _ref, unitOf: (id) => units[id]);
    if (!mounted) return;
    setState(() {
      _draft = r.draft;
      _changed = r.changed;
      _loaded = true;
    });
    if (!saved.isEmpty) await _save();
    // Ảnh còn trên máy từ lần trước (mất mạng / tắt ứng dụng): gửi tiếp ở nền.
    for (final p in _draft.allPhotos.where((p) => p.isLocal)) {
      unawaited(_upload(p));
    }
  }

  Future<void> _save() => CountStore.save(_account, d.job.id, widget.step, _draft);

  void _update(CountDraft next) {
    setState(() {
      _draft = next;
      if (_tried) _errs = _check();
    });
    unawaited(_save());
  }

  List<ProductCount> get _products => productCounts(d.lines, _ref, _draft, changed: _changed);

  // ── Đếm ─────────────────────────────────────────────────────────────────────

  /// Sau khi bấm "Đủ" (1.3.0+22): bỏ qua lần chạm trong 0,5 giây kế tiếp trên nút của mặt hàng khác — các thẻ dồn lên,
  /// chạm đúp không tính nhầm mặt hàng bên dưới.
  Timer? _okGuard;
  bool get _guarded => _okGuard?.isActive ?? false;

  @override
  void dispose() {
    _okGuard?.cancel();
    final id = d.job.id;
    scheduleMicrotask(() => FormFocus.leave(id));
    super.dispose();
  }

  void _ok(ProductCount p) {
    if (_guarded) return;
    _okGuard = Timer(const Duration(milliseconds: 500), () {});
    _changed = {..._changed}..removeWhere((k, _) => p.product.lots.any((l) => l.id == k));
    _update(markAll(_draft, p.product, _ref));
  }

  Future<void> _short(ProductCount p) async {
    if (_guarded) return;
    final r = await Navigator.of(context).push<ShortageResult>(MaterialPageRoute(
      builder: (_) => ShortageScreen(
        product: p.product,
        ref: _ref,
        action: _atBus ? 'receive_handover' : 'report_pickup_diff',
        counted: {for (final l in p.product.lots) if (_draft.lines[l.id] != null) l.id: _draft.lines[l.id]!.counted},
        info: _draft.shorts[p.key],
        otherPhotos: _actionPhotos(exceptShort: p.key).length,
      ),
    ));
    if (r == null || !mounted) return;
    _changed = {..._changed}..removeWhere((k, _) => p.product.lots.any((l) => l.id == k));
    _update(markShort(_draft, p.product, _ref, r.counted, r.info));
    for (final ph in r.info.photos.where((x) => x.isLocal)) {
      unawaited(_upload(ph));
    }
  }

  void _recount(ProductCount p) => _update(unmark(_draft, p.product));

  // ── Ảnh ─────────────────────────────────────────────────────────────────────

  /// Ảnh sẽ gửi kèm thao tác này (giống phần gửi ở [_submit]): tính chung tối đa 10 ảnh.
  List<Photo> _actionPhotos({String? exceptShort}) {
    final pickupShort = !_atBus && _anyShort;
    return [
      if (!pickupShort) ..._draft.goodsPhotos,
      for (final p in _products.where((p) => p.status == CountStatus.short && p.key != exceptShort)) ...?_draft.shorts[p.key]?.photos,
    ];
  }

  Future<void> _takeGoods() async {
    if (_actionPhotos().length >= PhotoService.maxPerAction) {
      TopNotice.show(photoLimitNote(), color: AppColors.red);
      return;
    }
    final f = await capturePhoto(context);
    if (f == null || !mounted) return;
    final kept = await SyncQueue.keepPhoto(f);
    if (!mounted) return;
    final p = Photo('', 'goods', localPath: kept, takenAt: DateTime.now(), lat: _lat, lng: _lng);
    _update(_draft.copyWith(goodsPhotos: [..._draft.goodsPhotos, p]));
    unawaited(_upload(p));
  }

  void _removeGoods(Photo p) {
    _update(_draft.copyWith(goodsPhotos: [for (final x in _draft.goodsPhotos) if (!identical(x, p)) x]));
    final path = p.localPath;
    if (path != null && !SyncQueue.instance.photoPathsInUse.contains(path)) {
      unawaited(File(path).delete().then<void>((_) {}, onError: (_) {}));
    }
  }

  /// Gửi ảnh ở nền; xong thì thay đường dẫn trên máy bằng địa chỉ trên máy chủ (bản lưu cập nhật theo).
  Future<void> _upload(Photo local) async {
    final path = local.localPath!;
    if (!File(path).existsSync()) return;
    setState(() => _uploading.add(path));
    try {
      final urls = await ref.read(xecaApiProvider).upload([File(path)]);
      if (!mounted || urls.isEmpty) return;
      final up = Photo(urls.first, local.kind, takenAt: local.takenAt, lat: local.lat, lng: local.lng);
      List<Photo> swap(List<Photo> ps) => [for (final x in ps) x.localPath == path ? up : x];
      _update(_draft.copyWith(
        goodsPhotos: swap(_draft.goodsPhotos),
        shorts: {
          for (final e in _draft.shorts.entries)
            e.key: ShortInfo(chip: e.value.chip, note: e.value.note, photos: swap(e.value.photos)),
        },
      ));
      unawaited(File(path).delete().then<void>((_) {}, onError: (_) {}));
    } on ApiException {
      // Mất mạng / lỗi gửi ảnh: ảnh vẫn nằm trên máy, đi theo hàng đợi khi xác nhận.
    } finally {
      if (mounted) setState(() => _uploading.remove(path));
    }
  }

  // ── Kiểm, gửi ───────────────────────────────────────────────────────────────

  bool get _anyShort => _products.any((p) => p.status == CountStatus.short);

  Map<String?, String> _check() {
    final out = <String?, String>{};
    final n = _actionPhotos().length;
    if (n > PhotoService.maxPerAction) {
      out['photos'] = 'Đang có $n ảnh, chỉ được ${PhotoService.maxPerAction} — bấm dấu × trên ảnh để xoá bớt';
    }
    if (!_atBus && _anyShort) return out;
    if (_draft.goodsPhotos.isEmpty) out['photo:goods'] = 'Chưa có ảnh hàng. Bấm nút trên để chụp.';
    if (_atBus) {
      if (_code.isEmpty) {
        out['code'] = 'Chưa gõ mã. Nhờ tài xế XECA đọc mã 6 số.';
      } else if (!RegExp(r'^\d{6}$').hasMatch(_code)) {
        out['code'] = 'Mã phải đủ 6 số. Hỏi lại tài xế XECA.';
      } else if (!handoverCodeMatches(d, _code)) {
        out['code'] = 'Mã chưa đúng. Hỏi lại tài xế XECA rồi gõ lại.';
      }
    }
    return out;
  }

  String _task(String? field) => switch (field) {
        'photo:goods' => 'chụp ảnh hàng',
        'photos' => 'xoá bớt ảnh',
        'code' => 'gõ đủ mã 6 số',
        _ => '',
      };

  void _scrollTo(String? field) {
    final c = (field == 'code' ? _codeKey : field == 'photo:goods' || field == 'photos' ? _photoKey : _topKey).currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.1);
  }

  Future<void> _submit() async {
    final errs = _check();
    if (errs.isNotEmpty) {
      setState(() {
        _tried = true;
        _errs = errs;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(errs.keys.first));
      return;
    }
    final short = _anyShort;
    final action = _atBus ? 'receive_handover' : (short ? 'report_pickup_diff' : 'pick_up');
    if (!d.driverActions.contains(action)) {
      await showBlocked(context, const Blocked('Đơn đã chuyển sang bước khác hoặc chưa tới lượt bạn.', 'bấm "Tôi hiểu rồi" để mở lại đơn.',
          then: BlockedThen.reload));
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
    final photos = [
      if (action != 'report_pickup_diff') ..._draft.goodsPhotos,
      if (short) for (final p in _products.where((p) => p.status == CountStatus.short)) ...?_draft.shorts[p.key]?.photos,
    ];
    final local = photos.where((p) => p.isLocal && File(p.localPath!).existsSync()).toList();
    // Hàng đợi gửi bản chép riêng của ảnh (gửi xong nó xoá bản chép) — bản đếm giữ ảnh của mình tới khi máy chủ ghi nhận,
    // bị từ chối thì mở lại vẫn còn nguyên số, lý do, ảnh.
    final queuePhotos = <Map<String, dynamic>>[
      for (final p in local) {'path': await SyncQueue.keepPhoto(File(p.localPath!)), 'kind': p.kind, ...p.meta()},
    ];
    if (!mounted) return;
    final input = <String, dynamic>{
      'lines': countLines(d.lines, _ref, _draft),
      if (photos.any((p) => !p.isLocal)) 'photos': [for (final p in photos.where((p) => !p.isLocal)) p.toJson()],
      if (_atBus) 'handover_code': _code,
    };
    setState(() => _busy = true);
    try {
      final r = await ActionRunner.run(
        account: _account, d: d, action: action, title: actionSpecs[action]?.title ?? action, input: input,
        pendingPhotos: queuePhotos,
        lat: _lat, lng: _lng, background: local.isNotEmpty,
      );
      // Chỉ xoá bản đếm khi máy chủ đã ghi nhận. Còn trong hàng đợi (mất mạng, ảnh đang gửi): hàng đợi gửi xong mới xoá
      // (CountStore.watchQueue). Báo thiếu ở kho: giữ phần đã đếm để khi kho sửa phiếu xong chỉ còn chụp ảnh và xác nhận.
      if (r.result == SubmitResult.sent && CountStore.stepOf(action) != null) {
        await CountStore.clear(_account, d.job.id, widget.step, deletePhotos: true);
      }
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DoneScreen(action: action, detail: d, queued: r.result == SubmitResult.queued, photosInBackground: local.isNotEmpty),
        ),
        result: true,
      );
    } on ApiException catch (e) {
      // Máy chủ từ chối ngay: hàng đợi không giữ thao tác này — bỏ bản chép ảnh của nó, bản đếm vẫn giữ ảnh gốc.
      final inUse = SyncQueue.instance.photoPathsInUse;
      for (final p in queuePhotos) {
        if (!inUse.contains('${p['path']}')) File('${p['path']}').delete().then<void>((_) {}, onError: (_) {});
      }
      // Mở khoá nút trước khi hiện khung "Vì sao / Bạn làm gì".
      if (mounted) setState(() => _busy = false);
      if (!mounted) return;
      final issues = e.details.map((m) => serverIssueFor(m, d)).toList();
      final inline = <String?, String>{
        for (final i in issues)
          if (i.field == F.handoverCode) 'code': i.message else if (i.field == F.photo('goods')) 'photo:goods': i.message,
      };
      if (inline.isNotEmpty && inline.length == issues.length) {
        setState(() {
          _tried = true;
          _errs = inline;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(inline.keys.first));
      } else if (await handleRunError(context, e) && mounted) {
        Navigator.of(context).pop(true);
      }
    } on Object {
      if (mounted) TopNotice.show(kNotSent, color: AppColors.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Giao diện ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final ps = _products;
    final todo = ps.where((p) => p.status == CountStatus.todo).toList();
    final done = ps.where((p) => p.status != CountStatus.todo).toList();
    final shorts = ps.where((p) => p.status == CountStatus.short).toList();
    final allCounted = _loaded && todo.isEmpty;
    final tail = splitCode(d.job.code).tail;
    final title = _atBus ? 'Nhận hàng tại bến' : 'Nhận hàng ở kho';
    final errs = _tried ? _errs : const <String?, String>{};
    final missingTasks = _tried ? [for (final k in errs.keys) _task(k)].where((t) => t.isNotEmpty).toList() : const <String>[];
    final pending = _check();

    final body = <Widget>[
      const OfflineStrip(),
      KeyedSubtree(key: _topKey, child: _ProgressCard(done: done.length, total: ps.length, tail: tail, sub: _progressSub(allCounted, shorts.length))),
      if (_loaded && todo.isNotEmpty) ...[
        StepTitle('Chưa đếm · ${todo.length} mặt hàng'),
        for (final p in todo) _TodoCard(p: p, onOk: () => _ok(p), onShort: () => _short(p)),
        if (done.isNotEmpty) StepTitle('Đã đếm · ${done.length} mặt hàng'),
      ] else
        const SizedBox(height: 12),
      for (final p in done) _DoneRow(p: p, onRecount: () => _recount(p)),
      if (_loaded && todo.isNotEmpty) ...[
        const SizedBox(height: 4),
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Đếm xong thì làm tiếp', style: AppTheme.sora(size: 17)),
            const SizedBox(height: 6),
            Text(_atBus ? '1. Chụp ảnh hàng' : '1. Chụp ảnh hàng trên xe', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
            Text(_atBus ? '2. Gõ mã 6 số tài xế XECA đọc' : '2. Xác nhận đã nhận hàng', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
          ]),
        ),
      ],
      if (allCounted && !_atBus && shorts.isNotEmpty) ...[
        const SizedBox(height: 6),
        FlowCard(
          color: AppColors.tintAmber,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Chưa nhận hàng được ngay', style: AppTheme.sora(size: 18, color: const Color(0xFF7A4A00))),
            const SizedBox(height: 6),
            Text(
                'Gửi báo thiếu để thủ kho sửa phiếu ${shorts.length == 1 ? 'còn ${qtyUnit(shorts.first.counted, shorts.first.product.unit)}' : 'theo số bạn đếm'}. '
                'Sửa xong điện thoại sẽ báo. Các mặt hàng đã đếm được giữ nguyên, bạn chỉ chụp ảnh rồi xác nhận.',
                style: AppTheme.manrope(size: 16, color: const Color(0xFF7A4A00))),
          ]),
        ),
        if (errs['photos'] != null) _ErrText(errs['photos']!),
      ],
      if (allCounted && (_atBus || shorts.isEmpty)) ...[
        StepTitle(_atBus ? 'Chụp ảnh hàng' : 'Chụp ảnh hàng trên xe'),
        KeyedSubtree(
          key: _photoKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PhotoSlot(
              key: const Key('photo-goods'),
              label: 'Chụp ảnh hàng',
              count: _draft.goodsPhotos.length,
              error: errs.containsKey('photo:goods'),
              uploading: _draft.goodsPhotos.any((p) => _uploading.contains(p.localPath)),
              onTake: _takeGoods,
            ),
            if (errs['photo:goods'] != null) _ErrText(errs['photo:goods']!),
            PhotoThumbs(photos: _draft.goodsPhotos, onRemove: _removeGoods, title: 'Ảnh hàng'),
            if (errs['photos'] != null) _ErrText(errs['photos']!),
          ]),
        ),
        if (!_atBus && d.doc('tokhai')?.status == 'issued')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(children: [
              const Icon(Icons.check, color: AppColors.green, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Đã có tờ khai điện tử',
                    style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF16794A))),
              ),
            ]),
          ),
        if (_atBus) ...[
          const StepTitle('Gõ mã 6 số tài xế XECA đọc'),
          KeyedSubtree(
            key: _codeKey,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CodeInput(
                error: errs.containsKey('code'),
                onChanged: (v) => setState(() {
                  _code = v;
                  if (_tried) _errs = _check();
                }),
              ),
              if (errs['code'] != null) _ErrText(errs['code']!),
              if (shorts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                      'Phần thiếu ${shortSummary(shorts).replaceFirst('Nhận thiếu ', '')} sẽ gửi sang máy tài xế XECA để họ xác nhận. '
                      'Bạn vẫn nhận hàng và chở đi bình thường.',
                      style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
                ),
            ]),
          ),
        ],
      ],
    ];

    final refuse = _atBus && d.driverActions.contains('refuse_handover');
    return Scaffold(
      appBar: AppBar(title: BarTitle(title)),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: body),
      bottomNavigationBar: !_loaded
          ? null
          : !allCounted
              ? _CountBottom(text: 'Còn ${todo.length} mặt hàng chưa đếm', link: refuse ? 'Hàng hỏng nặng, không nhận' : null, onLink: _refuse)
              : BottomBar(
                  label: _atBus ? 'Xác nhận đã nhận hàng' : (shorts.isEmpty ? 'Xác nhận đã nhận đủ hàng' : 'Gửi báo thiếu hàng cho kho'),
                  busy: _busy,
                  onPressed: _submit,
                  link: refuse ? 'Hàng hỏng nặng, không nhận' : null,
                  onLink: _refuse,
                  status: shorts.isNotEmpty && !_atBus
                      ? shortSummary(shorts)
                      : (pending.isEmpty
                          ? (shorts.isNotEmpty ? shortSummary(shorts) : null)
                          : (pending.length == 1 ? 'Còn 1 việc: ${_task(pending.keys.first)}' : 'Còn ${pending.length} việc ở trên')),
                  missing: missingTasks.isEmpty ? null : 'Còn thiếu ${missingTasks.length} việc: ${missingTasks.join('; ')}.',
                  onMissingTap: () => _scrollTo(errs.keys.firstOrNull),
                ),
    );
  }

  String _progressSub(bool allCounted, int shorts) {
    if (!allCounted) return 'Đã lưu trên máy. Thoát ra vào lại vẫn đếm tiếp từ đây.';
    if (shorts > 0) return 'Đếm xong. Có $shorts mặt hàng thiếu.';
    return _atBus ? 'Đếm xong. Chỉ còn chụp ảnh và gõ mã 6 số.' : 'Đếm xong. Chỉ còn chụp ảnh và xác nhận.';
  }

  Future<void> _refuse() async {
    final s = actionSpecs['refuse_handover'];
    if (s == null) return;
    await pushThenLeave(context, ActionFormScreen(spec: s, detail: d));
  }
}

class _ErrText extends StatelessWidget {
  const _ErrText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8, left: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.warning_amber_rounded, size: 20, color: Color(0xFFB42318))),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFFB42318)))),
        ]),
      );
}

/// Chưa đếm hết: chưa có nút xác nhận, chỉ dòng "Còn N mặt hàng chưa đếm".
class _CountBottom extends StatelessWidget {
  const _CountBottom({required this.text, this.link, this.onLink});
  final String text;
  final String? link;
  final VoidCallback? onLink;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (link != null)
              TextButton(
                key: const Key('bottom-link'),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouch)),
                onPressed: onLink,
                child: Text(link!, style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.red)),
              ),
            const SizedBox(height: 8),
            Text(text, key: const Key('form-status'), textAlign: TextAlign.center,
                style: AppTheme.manrope(size: 17, weight: FontWeight.w800, color: AppColors.inkSoft)),
          ]),
        ),
      );
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.done, required this.total, required this.tail, required this.sub});
  final int done;
  final int total;
  final String tail;
  final String sub;
  @override
  Widget build(BuildContext context) => FlowCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Đã đếm $done trên $total mặt hàng', key: const Key('count-progress'), style: AppTheme.sora(size: 18))),
            Text('Đơn $tail', style: AppTheme.manrope(size: 15, weight: FontWeight.w800, color: AppColors.inkSoft)),
          ]),
          const SizedBox(height: 10),
          // Nhiều mặt hàng (từ 10 trở lên): một thanh liền thay cho từng đoạn.
          if (total <= 8)
            Row(children: [
              for (var i = 0; i < total; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 9,
                    decoration: BoxDecoration(
                        color: i < done ? AppColors.green : AppColors.line, borderRadius: BorderRadius.circular(6)),
                  ),
                ),
              ],
            ])
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                  value: total == 0 ? 0 : done / total, minHeight: 9, color: AppColors.green, backgroundColor: AppColors.line),
            ),
          const SizedBox(height: 10),
          Text(sub, style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
        ]),
      );
}

/// Chữ trên nút "Đủ" của một mặt hàng ("Đủ 200") — câu ở màn Ghi hàng thiếu gọi đúng chữ này.
String okButton(Product p, Map<String, num> ref) => 'Đủ ${formatQty(p.lots.fold<num>(0, (a, l) => a + (ref[l.id] ?? l.qty)))}';

class _TodoCard extends StatelessWidget {
  const _TodoCard({required this.p, required this.onOk, required this.onShort});
  final ProductCount p;
  final VoidCallback onOk;
  final VoidCallback onShort;
  @override
  Widget build(BuildContext context) {
    final n = formatQty(p.expected);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FlowCard(
        border: p.changedNote == null ? null : AppColors.amber,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(p.product.name, style: AppTheme.sora(size: 17)),
          const SizedBox(height: 6),
          Text(qtyUnit(p.expected, p.product.unit), style: AppTheme.sora(size: 24)),
          if (p.product.lots.length > 1)
            Text('${p.product.lots.length} lô', style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
          if (p.changedNote != null)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(10)),
              child: Text(p.changedNote!, style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: const Color(0xFF7A4A00))),
            ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              flex: 11,
              child: FilledButton.icon(
                key: Key('count-ok-${productKey(p.product)}'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green,
                  minimumSize: const Size.fromHeight(kMainButtonHeight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: AppTheme.sora(size: 18, weight: FontWeight.w800),
                ),
                icon: const Icon(Icons.check),
                label: Text('Đủ $n'),
                onPressed: onOk,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 10,
              child: OutlinedButton(
                key: Key('count-short-${productKey(p.product)}'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(kMainButtonHeight),
                  side: const BorderSide(color: AppColors.inputBorder, width: 1.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  foregroundColor: AppColors.ink,
                  textStyle: AppTheme.sora(size: 18, weight: FontWeight.w800),
                ),
                onPressed: onShort,
                child: const Text('Thiếu'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _DoneRow extends StatelessWidget {
  const _DoneRow({required this.p, required this.onRecount});
  final ProductCount p;
  final VoidCallback onRecount;
  @override
  Widget build(BuildContext context) {
    final short = p.status == CountStatus.short;
    final ink = short ? const Color(0xFF7A4A00) : AppColors.ink;
    final reason = shortReason(p.short);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        key: Key('counted-${productKey(p.product)}'),
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        decoration: BoxDecoration(color: short ? AppColors.tintAmber : AppColors.tintGreen, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Icon(short ? Icons.warning_amber_rounded : Icons.check, color: short ? const Color(0xFF8A5A00) : AppColors.green, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.product.name, style: AppTheme.manrope(size: 16, color: ink)),
              Text.rich(TextSpan(children: [
                TextSpan(
                    text: short
                        ? '${formatQty(p.counted)} trên ${qtyUnit(p.expected, p.product.unit)}'
                        : 'Đủ ${qtyUnit(p.expected, p.product.unit)}',
                    style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: ink)),
                if (!short && p.product.lots.length > 1)
                  TextSpan(text: ' · cả ${p.product.lots.length} lô', style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
              ])),
              if (short)
                Text(
                    [
                      'Thiếu ${formatQty(p.missing)}',
                      if (reason.isNotEmpty) reason[0].toLowerCase() + reason.substring(1),
                      if ((p.short?.photos ?? const []).isNotEmpty) 'đã có ảnh',
                    ].join(' · '),
                    style: AppTheme.manrope(size: 15, color: ink)),
            ]),
          ),
          TextButton(
            key: Key('recount-${productKey(p.product)}'),
            style: TextButton.styleFrom(minimumSize: const Size(kMinTouch * 2, kMinTouch)),
            onPressed: onRecount,
            child: Text('Đếm lại', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.brand)),
          ),
        ]),
      ),
    );
  }
}

// ── 06 Ghi hàng thiếu ─────────────────────────────────────────────────────────

class ShortageResult {
  final Map<String, num> counted;
  final ShortInfo info;
  const ShortageResult(this.counted, this.info);
}

/// Một mặt hàng thiếu: lô nào thiếu (chỉ một lô thì bỏ câu này), số đếm được, lý do bằng nút, ảnh chỗ thiếu.
/// Nhiều lô cùng thiếu thì chọn từng lô và ghi số của lô đó.
class ShortageScreen extends StatefulWidget {
  const ShortageScreen(
      {super.key, required this.product, required this.ref, required this.action, this.counted = const {}, this.info, this.otherPhotos = 0});
  /// Số ảnh khác của cùng thao tác (ảnh hàng, ảnh của mặt hàng thiếu khác): tính chung tối đa 10 ảnh.
  final int otherPhotos;
  final Product product;
  final Map<String, num> ref;
  /// Để chọn bộ lý do ('report_pickup_diff' ở kho, 'receive_handover' ở bến).
  final String action;
  final Map<String, num> counted;
  final ShortInfo? info;
  @override
  State<ShortageScreen> createState() => _ShortageScreenState();
}

class _ShortageScreenState extends State<ShortageScreen> {
  late final Map<String, num> _counted = {for (final l in widget.product.lots) l.id: widget.counted[l.id] ?? _r(l)};
  late final Map<String, TextEditingController> _ctl = {for (final e in _counted.entries) e.key: TextEditingController(text: formatInput(e.value))};
  late String _lot = widget.product.lots.firstWhere((l) => _counted[l.id]! < _r(l), orElse: () => widget.product.lots.first).id;
  late String? _chip = widget.info?.chip;
  late final _note = TextEditingController(text: widget.info?.note ?? '');
  late List<Photo> _photos = [...?widget.info?.photos];
  bool _tried = false;
  final _qtyKey = GlobalKey(), _reasonKey = GlobalKey(), _photoKey = GlobalKey();

  num _r(ReqLine l) => widget.ref[l.id] ?? l.qty;
  Product get p => widget.product;
  ReqLine get _line => p.lots.firstWhere((l) => l.id == _lot);
  bool get _decimal => p.lots.any((l) => _r(l) != _r(l).roundToDouble());

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  Map<String, String> _check() {
    final out = <String, String>{};
    for (final l in p.lots) {
      final c = _counted[l.id]!;
      if (c > _r(l)) {
        out['qty'] = 'Số đếm được nhiều hơn số phải nhận ${qtyUnit(_r(l), l.unit)} — sửa lại${overNote(widget.action)}';
        break;
      }
    }
    if (!out.containsKey('qty') && !p.lots.any((l) => _counted[l.id]! < _r(l))) {
      out['qty'] = 'Số đếm được đang bằng số phải nhận — sửa số ở lô thiếu; nếu đủ hàng thì quay lại bấm "${okButton(p, widget.ref)}"';
    }
    if (_chip == null) out['reason'] = 'Chưa chọn lý do — bấm một lý do ở trên';
    if (_photos.isEmpty) out['photo'] = 'Chưa có ảnh chỗ thiếu. Bấm nút trên để chụp.';
    final n = _photos.length + widget.otherPhotos;
    if (n > PhotoService.maxPerAction) out['photo'] = 'Đang có $n ảnh, chỉ được ${PhotoService.maxPerAction} — bấm dấu × trên ảnh để xoá bớt';
    return out;
  }

  static const _taskOf = {'qty': 'sửa số đếm được', 'reason': 'chọn lý do', 'photo': 'chụp ảnh chỗ thiếu'};

  void _set(num v, {bool fromText = false}) {
    setState(() {
      _counted[_lot] = v < 0 ? 0 : v;
      if (!fromText) _ctl[_lot]!.text = formatInput(_counted[_lot]!);
    });
  }

  double? _lat, _lng;

  @override
  void initState() {
    super.initState();
    unawaited(LocationService.current().then((p) {
      _lat = p?.lat;
      _lng = p?.lng;
    }));
  }

  Future<void> _take() async {
    if (_photos.length + widget.otherPhotos >= PhotoService.maxPerAction) {
      TopNotice.show(photoLimitNote(), color: AppColors.red);
      return;
    }
    final f = await capturePhoto(context);
    if (f == null || !mounted) return;
    final takenAt = DateTime.now();
    final kept = await SyncQueue.keepPhoto(f);
    if (!mounted) return;
    // Ảnh hiện ngay sau khi chụp, không chờ lấy vị trí (vị trí đã lấy sẵn ở nền khi mở màn).
    setState(() => _photos = [..._photos, Photo('', 'damage', localPath: kept, takenAt: takenAt, lat: _lat, lng: _lng)]);
  }

  void _remove(Photo p) => setState(() => _photos = [for (final x in _photos) if (!identical(x, p)) x]);

  void _save() {
    final errs = _check();
    if (errs.isNotEmpty) {
      setState(() => _tried = true);
      final k = {'qty': _qtyKey, 'reason': _reasonKey, 'photo': _photoKey}[errs.keys.first]!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = k.currentContext;
        if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.1);
      });
      return;
    }
    Navigator.of(context).pop(ShortageResult(Map.of(_counted), ShortInfo(chip: _chip, note: _note.text.trim(), photos: _photos)));
  }

  @override
  Widget build(BuildContext context) {
    final errs = _tried ? _check() : const <String, String>{};
    final pending = _check();
    final l = _line;
    final lotNo = p.lots.indexOf(l) + 1;
    final multi = p.lots.length > 1;
    final total = p.lots.fold<num>(0, (a, x) => a + _counted[x.id]!);
    final expected = p.lots.fold<num>(0, (a, x) => a + _r(x));
    final miss = _r(l) - _counted[l.id]!;
    var n = 0;
    String num0() => '${++n}. ';
    return Scaffold(
      appBar: AppBar(title: const BarTitle('Ghi hàng thiếu')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        FlowCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, style: AppTheme.sora(size: 18)),
            const SizedBox(height: 4),
            Text('Phải nhận ${qtyUnit(expected, p.unit)}', style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
          ]),
        ),
        if (multi) ...[
          StepTitle('${num0()}Lô nào thiếu?'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final (i, x) in p.lots.indexed)
              ChoicePill(
                key: Key('lot-${x.id}'),
                text: _counted[x.id]! < _r(x)
                    ? 'Lô ${i + 1} · ${formatQty(_counted[x.id]!)}/${qtyUnit(_r(x), x.unit)}'
                    : 'Lô ${i + 1} · ${qtyUnit(_r(x), x.unit)}',
                selected: x.id == _lot,
                onTap: () => setState(() => _lot = x.id),
              ),
          ]),
        ],
        StepTitle(multi ? '${num0()}Lô $lotNo bạn đếm được bao nhiêu?' : '${num0()}Bạn đếm được bao nhiêu?'),
        if ((l.lot ?? '').isNotEmpty || l.expiredDate != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
                [if ((l.lot ?? '').isNotEmpty) 'Mã lô ${l.lot}', if (l.expiredDate != null) 'hạn dùng ${formatDate(l.expiredDate)}'].join(' · '),
                style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
          ),
        KeyedSubtree(
          key: _qtyKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            QtyField(
              key: ValueKey('qty-${l.id}'),
              id: l.id,
              controller: _ctl[l.id]!,
              refText: formatInput(_r(l)),
              allowDecimal: _decimal,
              unit: l.unit,
              error: errs.containsKey('qty'),
              onChanged: (t) {
                final v = qtyFromText(t, _r(l));
                if (v != null) _set(v, fromText: true);
              },
              onMinus: _counted[l.id]! <= 0 ? null : () => _set(_counted[l.id]! - 1),
              onPlus: _counted[l.id]! >= _r(l) ? null : () => _set(_counted[l.id]! + 1),
            ),
            if (miss > 0)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
                child: Text('Thiếu ${qtyUnit(miss, l.unit)} · cả mặt hàng còn ${qtyUnit(total, p.unit)}',
                    style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF7A4A00))),
              ),
            if (errs['qty'] != null) _ErrText(errs['qty']!),
          ]),
        ),
        StepTitle('${num0()}Vì sao thiếu?'),
        KeyedSubtree(
          key: _reasonKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ReasonChips(options: lineReasons(widget.action), value: _chip, error: errs.containsKey('reason'),
                onChanged: (c) => setState(() => _chip = c)),
            const SizedBox(height: 10),
            TextField(
              key: const Key('reason-note'),
              controller: _note,
              style: AppTheme.manrope(size: 16),
              decoration: const InputDecoration(hintText: 'Ghi thêm nếu cần'),
            ),
            if (errs['reason'] != null) _ErrText(errs['reason']!),
          ]),
        ),
        StepTitle('${num0()}Chụp ảnh chỗ thiếu'),
        KeyedSubtree(
          key: _photoKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PhotoSlot(key: const Key('photo-damage'), label: 'Chụp ảnh chỗ thiếu', count: _photos.length, error: errs.containsKey('photo'), onTake: _take),
            if (errs['photo'] != null) _ErrText(errs['photo']!),
            PhotoThumbs(photos: _photos, onRemove: _remove, title: 'Ảnh chỗ thiếu'),
          ]),
        ),
      ]),
      bottomNavigationBar: BottomBar(
        label: 'Lưu, đếm tiếp mặt hàng khác',
        onPressed: _save,
        status: pending.isEmpty ? null : (pending.length == 1 ? 'Còn 1 việc: ${_taskOf[pending.keys.first]}' : 'Còn ${pending.length} việc ở trên'),
        missing: errs.isEmpty ? null : 'Còn thiếu ${errs.length} việc: ${errs.keys.map((k) => _taskOf[k]).join('; ')}.',
      ),
    );
  }
}
