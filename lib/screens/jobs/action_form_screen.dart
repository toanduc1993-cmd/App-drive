import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/action_spec.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../providers/session_provider.dart';
import '../../services/api_client.dart';
import '../../services/device_info_service.dart';
import '../../services/location_service.dart';
import '../../services/photo_service.dart';
import '../../services/sync_queue.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../utils/uuid.dart';
import '../../widgets/account_badge.dart';
import '../../widgets/qty_field.dart';
import '../../widgets/top_notice.dart';
import '../../widgets/ui_kit.dart';
import 'job_detail_screen.dart' show absoluteUrl;

/// Form thao tác dùng chung, cấu hình theo [ActionSpec] (SPEC app tài xế §4.4).
/// Trả `true` khi server đã ghi nhận (hoặc trạng thái đã đổi → cần tải lại chi tiết).
///
/// 1.1.2+10 — gỡ các chỗ "bấm mà không đi tiếp": lỗi báo ngay tại ô (viền đỏ + chữ đỏ), cuộn tới ô lỗi đầu tiên, dòng lỗi đỏ
/// ngay trên nút; ô số có nút − / +; nút "Đủ hàng, đúng số"; lệch số ở bước 7 có ngay nút "Báo thiếu hàng cho kho";
/// ảnh đang tải không khoá nút xác nhận; tự tính khoảng cách ở bước 8, 11.
class ActionFormScreen extends ConsumerStatefulWidget {
  const ActionFormScreen({super.key, required this.spec, required this.detail, this.initialLines});
  final ActionSpec spec;
  final RequestDetail detail;

  /// Số đã nhập ở màn trước (bước 7: từ "Nhận hàng" chuyển sang "Báo thiếu hàng cho kho").
  final Map<String, LineEntry>? initialLines;

  @override
  ConsumerState<ActionFormScreen> createState() => _ActionFormScreenState();
}

class _ActionFormScreenState extends ConsumerState<ActionFormScreen> {
  late final ActionFormState _s = initialState(widget.spec, widget.detail);
  late final Map<String, num> _ref = referenceQty(widget.spec, widget.detail);

  /// Sinh 1 lần cho mỗi lần mở form: bấm gửi lại (mạng chập chờn) không ghi mốc 2 lần.
  final String _opId = uuidV4();
  bool _busy = false;
  bool _gpsBusy = false;

  /// Lỗi đang hiện: lỗi kiểm trên máy và lỗi máy chủ trả về.
  List<FormIssue> _issues = const [];
  /// Lỗi máy chủ trả về ở lần gửi gần nhất — giữ tới khi tài xế sửa đúng ô đó hoặc bấm gửi lại.
  List<FormIssue> _serverIssues = const [];
  /// Đã bấm xác nhận và còn lỗi → sửa tới đâu, dấu đỏ mất tới đó.
  bool _checking = false;

  /// Đã bấm "Đủ hàng, đúng số": danh sách dòng thu gọn.
  bool _collapsed = false;
  final Map<String, TextEditingController> _qtyCtl = {};

  /// Ảnh đang tải lên ở nền (theo đường dẫn tệp trên máy).
  final Set<String> _uploading = {};
  String? _photoNote;
  /// Thao tác đã vào hàng chờ cùng ảnh chưa tải xong — hàng chờ tự gửi ảnh, màn này không đụng tệp ảnh nữa.
  bool _submitted = false;

  final Map<String, GlobalKey> _keys = {};
  final GlobalKey _generalKey = GlobalKey();

  ActionSpec get spec => widget.spec;
  GlobalKey _k(String field) => _keys.putIfAbsent(field, GlobalKey.new);
  String? _err(String field) => _issues.where((i) => i.field == field).firstOrNull?.message;
  List<FormIssue> get _general => _issues.where((i) => i.field == null).toList();

  @override
  void initState() {
    super.initState();
    widget.initialLines?.forEach((id, e) {
      if (_s.lines.containsKey(id)) _s.lines[id] = LineEntry(e.qty, e.reason);
    });
    for (final e in _s.lines.entries) {
      _qtyCtl[e.key] = TextEditingController(text: formatInput(e.value.qty));
    }
    // Đang ở màn nhập của đơn này: nhắc việc của đơn khác không chen vào (PushListener).
    WidgetsBinding.instance.addPostFrameCallback((_) => FormFocus.enter(widget.detail.job.id));
    _locate();
  }

  @override
  void dispose() {
    final id = widget.detail.job.id;
    // Đổi sau khung hình: không báo cho người nghe giữa lúc cây giao diện đang gỡ.
    scheduleMicrotask(() => FormFocus.leave(id));
    for (final c in _qtyCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _gpsBusy = true);
    final p = await LocationService.current();
    if (!mounted) return;
    setState(() {
      _s.lat = p?.lat;
      _s.lng = p?.lng;
      _gpsBusy = false;
    });
    _recheck(p == null ? null : F.gps);
  }

  /// Sau lần bấm xác nhận còn lỗi: mỗi lần sửa thì kiểm lại để dấu đỏ ở ô đã sửa mất ngay. Lỗi máy chủ của ô [edited] cũng
  /// bỏ (tài xế vừa sửa ô đó); lỗi máy chủ ở ô khác và lỗi chung giữ tới lần gửi sau.
  void _recheck([String? edited]) {
    if (!_checking || !mounted) return;
    setState(() {
      if (edited != null) _serverIssues = _serverIssues.where((i) => i.field != edited).toList();
      _issues = [...checkForm(spec, widget.detail, _s), ..._serverIssues];
    });
  }

  /// Hiện lỗi: viền đỏ + chữ đỏ tại từng ô, dòng lỗi đỏ ngay trên nút, rồi cuộn tới ô lỗi ĐẦU TIÊN (từ trên xuống).
  void _showIssues(List<FormIssue> issues, {bool fromServer = false}) {
    setState(() {
      _serverIssues = fromServer ? issues : const [];
      _issues = issues;
      _checking = true;
      // Lỗi nằm trong danh sách dòng đang thu gọn → mở ra để thấy.
      if (issues.any((i) => F.isLine(i.field) || i.field == F.diff)) _collapsed = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFirstIssue());
  }

  void _scrollToFirstIssue() {
    if (!mounted || _issues.isEmpty) return;
    final first = _issues.first;
    final c = (first.field == null ? _generalKey : _k(first.field!)).currentContext ?? _generalKey.currentContext;
    if (c == null) return;
    Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), curve: Curves.easeOut, alignment: 0.15);
  }

  /// Chụp → giữ bản sao trong thư mục app → tải lên Ở NỀN. Không khoá nút xác nhận (1.1.2+10): bấm xác nhận khi ảnh chưa tải
  /// xong thì thao tác vào hàng chờ đồng bộ cùng ảnh (SPEC app §4.8).
  Future<void> _takePhoto(String kind) async {
    if (_s.photos.length >= PhotoService.maxPerAction) {
      setState(() => _photoNote = 'Đã đủ ${PhotoService.maxPerAction} ảnh — bấm dấu × trên ảnh để xoá bớt rồi chụp thêm');
      return;
    }
    final f = await PhotoService.capture();
    if (f == null || !mounted) return;
    // Thời điểm + toạ độ lúc chụp (YCBS-01 §12.4): vị trí đã lấy khi mở form, lấy lại nếu chưa có.
    final takenAt = DateTime.now();
    if (_s.lat == null) await _locate();
    if (!mounted) return;
    final kept = await SyncQueue.keepPhoto(f);
    if (!mounted) return;
    final local = Photo('', kind, localPath: kept, takenAt: takenAt, lat: _s.lat, lng: _s.lng);
    setState(() {
      _s.photos.add(local);
      _uploading.add(kept);
      _photoNote = null;
    });
    _recheck(F.photo(kind));
    unawaited(_upload(local));
  }

  Future<void> _upload(Photo local) async {
    final kept = local.localPath!;
    try {
      final urls = await ref.read(xecaApiProvider).upload([File(kept)]);
      if (!mounted || _submitted) return; // thao tác đã vào hàng chờ cùng tệp ảnh này — hàng chờ tự gửi
      final i = _s.photos.indexOf(local);
      setState(() {
        _uploading.remove(kept);
        if (i >= 0 && urls.isNotEmpty) {
          _s.photos[i] = Photo(urls.first, local.kind, takenAt: local.takenAt, lat: local.lat, lng: local.lng);
        }
      });
      if (urls.isNotEmpty || i < 0) unawaited(File(kept).delete().then<void>((_) {}, onError: (_) {}));
    } on ApiException catch (e) {
      if (!mounted || _submitted) return;
      setState(() {
        _uploading.remove(kept);
        if (e.code == 'NETWORK') {
          _photoNote = 'Chưa có mạng — ảnh sẽ tự gửi khi có mạng, bạn vẫn bấm xác nhận được';
        } else {
          _s.photos.remove(local);
          _photoNote = 'Ảnh vừa chụp không gửi được — bấm nút ảnh để chụp lại';
        }
      });
      _recheck();
    }
  }

  void _removePhoto(Photo p) {
    setState(() {
      _s.photos.remove(p);
      if (p.localPath != null) _uploading.remove(p.localPath);
    });
    _recheck();
  }

  Future<void> _pickTime() async {
    final r = pickupPickerRange(DateTime.now(), picked: _s.pickupTime, requestedDate: widget.detail.job.requestedDate);
    final init = r.initial;
    final date = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: r.first,
      lastDate: r.last,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(init));
    if (time == null) return;
    setState(() => _s.pickupTime = DateTime(date.year, date.month, date.day, time.hour, time.minute));
    _recheck();
  }

  // ── Số theo dòng ────────────────────────────────────────────────────────────

  void _setQty(String id, num q, {bool fromText = false}) {
    setState(() {
      _s.lines[id]!.qty = q;
      if (!fromText) _qtyCtl[id]!.text = formatInput(q);
    });
    _recheck();
  }

  /// "Đủ hàng, đúng số": mọi dòng = số tham chiếu, thu gọn danh sách.
  void _allOk() {
    setState(() {
      for (final e in _s.lines.entries) {
        e.value.qty = _ref[e.key] ?? e.value.qty;
        e.value.reason = '';
        _qtyCtl[e.key]!.text = formatInput(e.value.qty);
      }
      _collapsed = true;
    });
    _recheck();
  }

  bool get _diff => hasDiff(spec, widget.detail, _s);

  /// Bước 7 lệch số: không bắt tài xế quay ra tìm nút khác — chuyển thẳng sang "Báo thiếu hàng cho kho", mang theo số đã nhập.
  bool get _canReportShortage =>
      spec.noDiff && _diff && widget.detail.driverActions.contains('report_pickup_diff') && actionSpecs['report_pickup_diff'] != null;

  Future<void> _goReportShortage() async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ActionFormScreen(
        spec: actionSpecs['report_pickup_diff']!,
        detail: widget.detail,
        initialLines: {for (final e in _s.lines.entries) e.key: LineEntry(e.value.qty, e.value.reason)},
      ),
    ));
    if (done == true && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _submit() async {
    final issues = checkForm(spec, widget.detail, _s);
    if (issues.isNotEmpty) {
      _showIssues(issues);
      return;
    }
    if (spec.confirmOnly || spec.danger) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(spec.title),
          content: Text(
            'Xác nhận "${spec.button}" cho ${widget.detail.job.code}?\n'
            'Thực hiện với tư cách ${ref.read(sessionProvider).me?.username ?? ''}.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(spec.button)),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _busy = true;
      _issues = const [];
      _serverIssues = const [];
    });
    // Giờ và toạ độ lấy LÚC BẤM XÁC NHẬN (YCBS-01 §12.1), kể cả khi ngoại tuyến.
    final clientTime = DateTime.now();
    try {
      final ctx = <String, dynamic>{
        'op_id': _opId,
        'client_time': clientTime.toUtc().toIso8601String(),
        'device': await DeviceInfoService.getDeviceId(),
        if (_s.lat != null) 'lat': _s.lat,
        if (_s.lng != null) 'lng': _s.lng,
      };
      final account = TokenStorage.normalize(ref.read(sessionProvider).me?.username ?? '');
      // Từ đây tới lúc dựng xong thao tác không có chỗ chờ nào: danh sách ảnh không đổi giữa chừng.
      final background = _uploading.isNotEmpty;
      if (background) _submitted = true;
      final item = QueueItem(
        id: _opId, account: account, requestId: widget.detail.job.id, requestCode: widget.detail.job.code,
        action: spec.name, title: spec.title, input: buildInput(spec, widget.detail, _s),
        pendingPhotos: [for (final p in _s.photos.where((p) => p.isLocal)) {'path': p.localPath, 'kind': p.kind, ...p.meta()}],
        ctx: ctx, createdAt: clientTime,
      );
      if (background) {
        // Ảnh còn đang tải: không bắt tài xế chờ — thao tác vào hàng chờ đồng bộ cùng ảnh, gửi ở nền.
        await SyncQueue.instance.enqueue(item);
        if (!mounted) return;
        TopNotice.show('Đã ghi nhận: ${spec.title} — đang gửi ảnh ở nền', color: AppColors.green);
        Navigator.of(context).pop(true);
        return;
      }
      // Ghi vào hàng đợi rồi gửi ngay; có mạng thì như cũ, mất mạng thì đồng bộ sau (SPEC app §4.8).
      final result = await SyncQueue.instance.submit(item, expectedVersion: widget.detail.version);
      if (!mounted) return;
      TopNotice.show(
        result == SubmitResult.sent ? 'Đã ghi nhận: ${spec.title}' : 'Đã ghi nhận: ${spec.title} — sẽ tự gửi khi có mạng',
        color: AppColors.green,
      );
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'VERSION_CONFLICT' || e.code == 'INVALID_TRANSITION' || e.code == 'NOT_FOUND') {
        TopNotice.show(e.message, color: AppColors.amber);
        Navigator.of(context).pop(true);
        return;
      }
      _showIssues(e.details.isEmpty ? [FormIssue(null, e.message)] : e.details.map(serverIssue).toList(), fromServer: true);
    } catch (e) {
      if (mounted) _showIssues([const FormIssue(null, 'Chưa gửi được — kiểm tra mạng rồi bấm lại nút xác nhận')], fromServer: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final geo = geoCheck(spec, d, _s);
    final geoText = _gpsBusy ? null : geoExplain(geo);
    final reasonRequired = spec.reason == Need.required || (geo?.far ?? false);
    return Scaffold(
      appBar: AppBar(
        title: Text(spec.title),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 8),
            child: Center(child: AccountBadge()),
          ),
        ],
      ),
      // Dựng toàn bộ trang (không dựng lười) để ô lỗi nào cũng có sẵn mà cuộn tới.
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${d.job.code} · Bước ${spec.step}', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
            if (spec.hint != null) ...[
              const SizedBox(height: 8),
              AppCard(child: Text(spec.hint!, style: AppTheme.manrope(size: 14))),
            ],
            if (_docLabel(d) != null || _err(F.doc) != null) ...[
              const SizedBox(height: 12),
              _marked(
                F.doc,
                AppCard(
                  child: Row(children: [
                    const Icon(Icons.description_outlined, color: AppColors.brand),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_docLabel(d) ?? 'Chưa có chứng từ', style: AppTheme.manrope(size: 15, weight: FontWeight.w700))),
                  ]),
                ),
              ),
            ],
            if (_s.shownHandoverCode != null) ...[
              const SizedBox(height: 16),
              AppCard(
                child: Column(children: [
                  Text('Mã bàn giao — đọc cho tài xế đối tác', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
                  const SizedBox(height: 4),
                  Text(_s.shownHandoverCode!, style: AppTheme.sora(size: 34, color: AppColors.brand).copyWith(letterSpacing: 8)),
                ]),
              ),
            ],
            if (spec.pickupTime) ...[
              const SizedBox(height: 16),
              _marked(
                F.pickupTime,
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: const Icon(Icons.schedule),
                  title: Text(_s.pickupTime == null ? 'Chọn ngày giờ nhận tại bến' : formatDateTime(_s.pickupTime)),
                  trailing: const Icon(Icons.edit_calendar_outlined),
                  onTap: _pickTime,
                ),
              ),
            ],
            if (spec.lineMode != LineMode.none) ...[const SizedBox(height: 16), ..._linesSection(d)],
            if (spec.keeper) ...[
              const SizedBox(height: 16),
              TextField(
                key: _k(F.keeper),
                decoration: InputDecoration(
                  labelText: 'Tên thủ kho xác nhận',
                  prefixIcon: const Icon(Icons.badge_outlined),
                  errorText: _err(F.keeper), errorMaxLines: 3,
                ),
                onChanged: (v) {
                  _s.keeperName = v;
                  _recheck();
                },
              ),
            ],
            if (spec.receiverName) ...[
              const SizedBox(height: 16),
              TextField(
                key: _k(F.receiverName),
                decoration: InputDecoration(
                  labelText: 'Tên người nhận (nhân viên bưu điện)',
                  prefixIcon: const Icon(Icons.person_outline),
                  errorText: _err(F.receiverName), errorMaxLines: 3,
                ),
                onChanged: (v) {
                  _s.receiverName = v;
                  _recheck();
                },
              ),
            ],
            if (spec.handoverCode) ...[
              const SizedBox(height: 16),
              TextField(
                key: _k(F.handoverCode),
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: 'Mã bàn giao (6 số, do tài xế XECA đọc)',
                  prefixIcon: const Icon(Icons.pin_outlined),
                  errorText: _err(F.handoverCode), errorMaxLines: 3,
                ),
                onChanged: (v) {
                  _s.handoverCode = v.trim();
                  _recheck(F.handoverCode);
                },
              ),
            ],
            if (spec.busTrip) ...[
              const SizedBox(height: 16),
              TextField(
                key: _k(F.busTrip),
                maxLength: 50,
                decoration: InputDecoration(
                  labelText: 'Chuyến xe khách (nếu đã biết)',
                  prefixIcon: const Icon(Icons.directions_bus_outlined),
                  errorText: _err(F.busTrip), errorMaxLines: 3,
                ),
                onChanged: (v) {
                  _s.busTrip = v;
                  _recheck();
                },
              ),
            ],
            if (spec.noSignature)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _s.noSignature,
                onChanged: (v) => setState(() => _s.noSignature = v == true),
                title: const Text('Bên nhận không ký'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            if (spec.reason != Need.none) ...[
              const SizedBox(height: 16),
              // Bước 8, 11: ứng dụng tự tính khoảng cách — ở xa thì nói rõ vì sao phải ghi lý do, không chờ máy chủ từ chối.
              if (geoText != null) ...[
                Container(
                  key: const Key('geo-explain'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.place_outlined, size: 20, color: AppColors.amber),
                    const SizedBox(width: 8),
                    Expanded(child: Text(geoText, style: AppTheme.manrope(size: 14, color: AppColors.inkSoft))),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                key: _k(F.reason),
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: reasonRequired ? 'Lý do (phải ghi)' : 'Lý do / ghi chú (nếu có)',
                  errorText: _err(F.reason), errorMaxLines: 3,
                ),
                onChanged: (v) {
                  _s.reason = v;
                  _recheck(F.reason);
                },
              ),
            ],
            if (spec.allowPhotos || spec.photoOnDiff) ...[const SizedBox(height: 16), _photos()],
            const SizedBox(height: 16),
            _gpsRow(geo),
            if (_general.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                key: _generalKey,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.tintRed, borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final e in _general) Text('• ${e.message}', style: AppTheme.manrope(size: 14, color: AppColors.red)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Dòng lỗi luôn nhìn thấy ngay trên nút: lỗi đầu tiên (+ số lỗi còn lại); bấm để cuộn tới ô lỗi đầu tiên.
              if (_issues.isNotEmpty)
                InkWell(
                  key: const Key('form-error-summary'),
                  onTap: _scrollToFirstIssue,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      const Icon(Icons.error_outline, size: 18, color: AppColors.red),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          errorSummary(_issues),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.manrope(size: 13.5, weight: FontWeight.w700, color: AppColors.red),
                        ),
                      ),
                    ]),
                  ),
                ),
              // Người thao tác luôn hiện rõ — tránh làm nhầm tài khoản khi máy lưu nhiều tài khoản (SPEC §4.6).
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Thực hiện với tư cách ${ref.watch(sessionProvider).me?.username ?? ''}',
                  textAlign: TextAlign.center,
                  style: AppTheme.manrope(size: 13, color: AppColors.secondary),
                ),
              ),
              if (_canReportShortage)
                FilledButton(
                  key: const Key('btn-report-shortage-bottom'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.amber),
                  onPressed: _busy ? null : _goReportShortage,
                  child: const Text('Báo thiếu hàng cho kho'),
                )
              else
                FilledButton(
                  key: const Key('btn-submit'),
                  style: spec.danger ? FilledButton.styleFrom(backgroundColor: AppColors.red) : null,
                  // Ảnh đang tải KHÔNG khoá nút (1.1.2+10).
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(spec.button),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bọc một mục: có lỗi thì viền đỏ và chữ đỏ ngay dưới.
  Widget _marked(String field, Widget child) {
    final err = _err(field);
    return Column(
      key: _k(field),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (err == null)
          child
        else
          DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(border: Border.all(color: AppColors.red, width: 2), borderRadius: BorderRadius.circular(16)),
            child: child,
          ),
        if (err != null) _errText(err),
      ],
    );
  }

  Widget _errText(String text) => Padding(
        padding: const EdgeInsets.only(top: 6, left: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.error_outline, size: 16, color: AppColors.red)),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: AppTheme.manrope(size: 13.5, weight: FontWeight.w700, color: AppColors.red))),
        ]),
      );

  /// Số chứng từ để đối chiếu: tờ khai điện tử (b7, b9 — dòng theo lô hiện ngay bên dưới), phiếu xuất kho PX (b17).
  String? _docLabel(RequestDetail d) {
    if (spec.step == 7 || spec.name == 'receive_handover') {
      final tk = d.doc('tokhai');
      return tk == null ? (spec.name == 'pick_up' ? 'Chưa có tờ khai — đang chờ kho tổng xuất kho' : null) : 'Tờ khai điện tử số ${tk.no}';
    }
    if (spec.step == 17) {
      final px = d.doc('px');
      return px == null ? null : 'Phiếu xuất kho số ${px.no}';
    }
    return null;
  }

  List<Widget> _linesSection(RequestDetail d) {
    final editable = spec.lineMode == LineMode.editable;
    final diffErr = _err(F.diff);
    return [
      Text(
        editable ? 'Số thực tế từng dòng' : 'Đối chiếu danh mục (đúng lô, đúng số)',
        style: AppTheme.sora(size: 15),
      ),
      const SizedBox(height: 8),
      if (editable && spec.quickAll && _collapsed)
        Container(
          key: const Key('lines-all-ok'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.tintGreen, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.check_circle, color: AppColors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Đủ hàng, đúng số — ${d.lines.length} dòng',
                    style: AppTheme.manrope(size: 15, weight: FontWeight.w800, color: AppColors.ink)),
              ),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('btn-has-diff'),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Có dòng thiếu / lệch'),
              onPressed: () => setState(() => _collapsed = false),
            ),
          ]),
        )
      else ...[
        if (editable && spec.quickAll) ...[
          FilledButton.tonalIcon(
            key: const Key('btn-all-ok'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            icon: const Icon(Icons.done_all),
            label: const Text('Đủ hàng, đúng số'),
            onPressed: _allOk,
          ),
          const SizedBox(height: 10),
        ],
        for (final l in d.lines) _lineRow(d, l),
      ],
      // Bước 7: số khác số kho đã xuất → hiện ngay lối đi tiếp.
      if (spec.noDiff && _diff)
        Container(
          key: _k(F.diff),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.tintAmber,
            borderRadius: BorderRadius.circular(16),
            border: diffErr == null ? null : Border.all(color: AppColors.red, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Số nhận khác số kho đã xuất', style: AppTheme.manrope(size: 15, weight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 4),
            Text(
              _canReportShortage
                  ? 'Chưa xác nhận nhận hàng được. Báo cho kho để thủ kho sửa lại số xuất — số bạn vừa nhập được mang theo.'
                  : 'Chưa xác nhận nhận hàng được. Gọi vận hành XECA để được hướng dẫn.',
              style: AppTheme.manrope(size: 14, color: AppColors.inkSoft),
            ),
            if (_canReportShortage) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('btn-report-shortage'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.amber, minimumSize: const Size.fromHeight(52)),
                icon: const Icon(Icons.report_problem_outlined),
                label: const Text('Báo thiếu hàng cho kho'),
                onPressed: _goReportShortage,
              ),
            ],
            if (diffErr != null) _errText(diffErr),
          ]),
        )
      else if (diffErr != null)
        KeyedSubtree(key: _k(F.diff), child: _errText(diffErr)),
    ];
  }

  Widget _lineRow(RequestDetail d, ReqLine l) {
    final ref = _ref[l.id] ?? l.qty;
    final entry = _s.lines[l.id];
    final diff = entry != null && entry.qty != ref;
    final qtyErr = _err(F.line(l.id));
    final reasonErr = _err(F.lineReason(l.id));
    final decimal = ref != ref.roundToDouble();
    final refWord = switch (spec.name) { 'receive_handover' => 'Tài xế XECA giao', _ => 'Kho xuất' };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.productName.trim().isNotEmpty ? l.productName : l.productCode, style: AppTheme.manrope(size: 15, weight: FontWeight.w700)),
            Text(
              [
                if (l.productName.trim().isNotEmpty) l.productCode,
                if (l.lot != null) 'Lô ${l.lot}',
                if (l.expiredDate != null) 'HSD ${formatDate(l.expiredDate)}',
              ].join(' · '),
              style: AppTheme.manrope(size: 13, color: AppColors.secondary),
            ),
            const SizedBox(height: 2),
            Text('$refWord: ${formatQty(ref)} ${l.unit ?? ''}'.trim(), style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
            if (spec.lineMode == LineMode.editable && entry != null) ...[
              const SizedBox(height: 8),
              Text(spec.name == 'deliver' ? 'Số thực giao' : 'Số thực nhận', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
              const SizedBox(height: 4),
              KeyedSubtree(
                key: _k(F.line(l.id)),
                child: QtyField(
                  id: l.id,
                  controller: _qtyCtl[l.id]!,
                  refText: formatInput(ref),
                  allowDecimal: decimal,
                  error: qtyErr != null,
                  onChanged: (v) {
                    final q = qtyFromText(v, ref);
                    if (q != null) _setQty(l.id, q, fromText: true);
                  },
                  onMinus: entry.qty <= 0 ? null : () => _setQty(l.id, entry.qty - 1 < 0 ? 0 : entry.qty - 1),
                  onPlus: entry.qty >= ref ? null : () => _setQty(l.id, entry.qty + 1 > ref ? ref : entry.qty + 1),
                ),
              ),
              if (qtyErr != null) _errText(qtyErr),
              // Bước 7 "Nhận hàng" không ghi lý do ở đây — lý do ghi ở màn "Báo thiếu hàng cho kho".
              if (diff && !spec.noDiff) ...[
                const SizedBox(height: 10),
                TextFormField(
                  key: _k(F.lineReason(l.id)),
                  initialValue: entry.reason,
                  decoration: InputDecoration(
                    labelText: 'Lý do thiếu / lệch (phải ghi)',
                    errorText: reasonErr, errorMaxLines: 3,
                  ),
                  onChanged: (v) {
                    entry.reason = v;
                    _recheck();
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _photos() {
    final kinds = {
      ...spec.requiredPhotoKinds,
      if (spec.photoOnDiff || spec.requiredPhotoKinds.isEmpty) 'damage',
    }.toList();
    final errs = [
      for (final i in _issues)
        if (i.field == F.photos || (i.field?.startsWith('photo:') ?? false)) i,
    ];
    bool missing(String k) => errs.any((i) => i.field == F.photo(k) || i.field == F.photos);
    return Column(
      key: _k(F.photos),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ảnh', style: AppTheme.sora(size: 15)),
        const SizedBox(height: 8),
        // Chữ đỏ nằm ngay dưới đúng nút ảnh còn thiếu (không dồn xuống dưới cả cụm nút).
        for (final k in kinds) ...[
          if (k != kinds.first) const SizedBox(height: 8),
          OutlinedButton.icon(
            key: _k(F.photo(k)),
            style: missing(k)
                ? OutlinedButton.styleFrom(foregroundColor: AppColors.red, side: const BorderSide(color: AppColors.red, width: 2))
                : null,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text('${photoKindLabel[k]}${spec.requiredPhotoKinds.contains(k) ? ' (phải có)' : ''}'),
            onPressed: () => _takePhoto(k),
          ),
          for (final e in errs)
            if (e.field == F.photo(k)) _errText(e.message),
        ],
        for (final e in errs)
          if (!kinds.any((k) => e.field == F.photo(k))) _errText(e.message),
        if (_uploading.isNotEmpty)
          Padding(
            key: const Key('photo-uploading-note'),
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Đang gửi ảnh ở nền — bạn vẫn bấm xác nhận được', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
              ),
            ]),
          ),
        if (_photoNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_photoNote!, style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: AppColors.amber)),
          ),
        if (_s.photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _s.photos)
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: p.isLocal
                          ? Image.file(File(p.localPath!), width: 88, height: 88, fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(width: 88, height: 88, color: AppColors.tintGrey))
                          : Image.network(
                              absoluteUrl(p.url),
                              width: 88,
                              height: 88,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(width: 88, height: 88, color: AppColors.tintGrey),
                            ),
                    ),
                    if (p.isLocal)
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: _uploading.contains(p.localPath)
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.cloud_off, size: 16, color: Colors.white),
                      ),
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        color: Colors.black54,
                        child: Text(
                          photoKindLabel[p.kind] ?? p.kind,
                          style: const TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: () => _removePhoto(p),
                        child: const CircleAvatar(
                          radius: 12,
                          backgroundColor: Colors.black54,
                          child: Icon(Icons.close, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _gpsRow(GeoCheck? geo) {
    final has = _s.lat != null;
    final err = _err(F.gps);
    final text = _gpsBusy
        ? 'Đang lấy vị trí…'
        : has
        ? (geo?.distanceM != null ? 'Đã lấy được vị trí — cách ${geo!.label} ${formatDistance(geo.distanceM!)}' : 'Đã lấy được vị trí')
        : spec.gps == Need.required
        ? 'Chưa lấy được vị trí — bật Định vị rồi bấm "Lấy lại"'
        : 'Chưa lấy được vị trí — bước này vẫn gửi được';
    return Column(
      key: _k(F.gps),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.only(left: 8),
          decoration: err == null
              ? null
              : BoxDecoration(border: Border.all(color: AppColors.red, width: 2), borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(
                has ? Icons.my_location : Icons.location_disabled,
                size: 18,
                color: has ? AppColors.green : AppColors.amber,
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(text, style: AppTheme.manrope(size: 13, color: AppColors.secondary))),
              TextButton(onPressed: _gpsBusy ? null : _locate, child: const Text('Lấy lại')),
            ],
          ),
        ),
        if (err != null) _errText(err),
      ],
    );
  }
}

String formatInput(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Dòng lỗi ngay trên nút: lỗi đầu tiên, kèm "và N lỗi khác".
String errorSummary(List<FormIssue> issues) =>
    issues.length > 1 ? '${issues.first.message} (và ${issues.length - 1} lỗi khác)' : issues.first.message;
