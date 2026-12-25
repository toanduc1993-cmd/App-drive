import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/action_spec.dart';
import '../../models/job_view.dart';
import '../../models/models.dart';
import '../../models/reasons.dart';
import '../../models/server_errors.dart';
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
import '../../widgets/flow_kit.dart';
import '../../widgets/qty_field.dart';
import '../../widgets/top_notice.dart';
import 'done_screen.dart';
import 'step_screens.dart' show HandoverScreen;

/// Màn nhập của một thao tác (đợt B — bản phác `_xem-thu/giao-dien-dot-B`): mỗi màn một việc, các việc đánh số 1, 2, 3; nút chính
/// cố định ở đáy. Trước khi bấm chỉ ghi "Còn N việc"; bấm mà còn thiếu thì cuộn tới chỗ thiếu đầu tiên, viền đỏ, chữ đỏ ngay dưới
/// và dòng "Còn thiếu…" trên nút. Ảnh đang tải hay mất mạng không khoá nút. Xong thì sang màn "Xong".
/// Trả `true` cho màn gọi khi máy chủ đã ghi nhận (hoặc đơn đã đổi → cần tải lại).
class ActionFormScreen extends ConsumerStatefulWidget {
  const ActionFormScreen({super.key, required this.spec, required this.detail, this.initialLines, this.initialIssues = const [], this.clock});
  final ActionSpec spec;
  final RequestDetail detail;

  /// Đồng hồ của màn "Hẹn giờ nhận ở bến" (để kiểm thử ngày đã qua / giờ đã qua); null = giờ máy.
  final DateTime Function()? clock;

  /// Số đã đếm ở màn trước (bước 7: "Nhận hàng ở kho" → "Báo thiếu hàng").
  final Map<String, LineEntry>? initialLines;

  /// Lỗi máy chủ có sẵn khi mở (bấm "Tôi đã tới bến" từ thẻ đơn, máy chủ đòi lý do vì vị trí).
  final List<FormIssue> initialIssues;

  @override
  ConsumerState<ActionFormScreen> createState() => _ActionFormScreenState();
}

/// Tên màn theo bản phác.
String screenTitle(ActionSpec spec) => switch (spec.name) {
      'schedule' => 'Hẹn giờ nhận ở bến',
      'decline_hn' => 'Không nhận việc',
      'pick_up' => 'Nhận hàng ở kho',
      'report_pickup_diff' => 'Báo thiếu hàng',
      'request_handover' => 'Tôi đã tới bến',
      'receive_handover' => 'Nhận hàng tại bến',
      'refuse_handover' => 'Không nhận hàng',
      'request_stock_in' => 'Đã về tới kho',
      'deliver' => 'Giao cho bưu điện',
      'delivery_failed' => 'Không giao được',
      'complete' => 'Chụp phiếu, hoàn tất',
      _ => spec.title,
    };

String _buttonOf(ActionSpec spec) => switch (spec.name) {
      'pick_up' || 'receive_handover' => 'Xác nhận đã nhận hàng',
      'report_pickup_diff' => 'Gửi báo thiếu hàng cho kho',
      'refuse_handover' => 'Từ chối nhận hàng',
      'delivery_failed' => 'Báo không giao được',
      'decline_hn' => 'Báo không nhận việc',
      'deliver' => 'Xác nhận đã giao',
      'complete' => 'Hoàn tất đơn',
      'request_handover' || 'request_stock_in' => 'Gửi lại',
      _ => spec.button,
    };

final _hm = DateFormat('HH:mm');
final _dm = DateFormat('dd/MM');

class _ActionFormScreenState extends ConsumerState<ActionFormScreen> with WidgetsBindingObserver {
  late final ActionFormState _s = initialState(widget.spec, widget.detail);
  late final Map<String, num> _ref = referenceQty(widget.spec, widget.detail);

  /// Sinh 1 lần cho mỗi lần mở màn: bấm gửi lại (mạng chập chờn) không ghi mốc 2 lần.
  final String _opId = uuidV4();
  bool _busy = false;
  /// Đang lấy lại vị trí khi bấm nút (giao bưu điện, không giao được): nút hiện "Đang lấy vị trí…".
  bool _locating = false;

  List<FormIssue> _issues = const [];
  List<FormIssue> _serverIssues = const [];
  /// Đã bấm nút chính mà còn thiếu → sửa tới đâu, dấu đỏ mất tới đó.
  bool _checking = false;

  final Map<String, TextEditingController> _qtyCtl = {};
  /// Báo thiếu: dòng đang mở để sửa số.
  final Set<String> _open = {};
  /// Lý do theo dòng: nút đã chọn + ghi thêm.
  final Map<String, String?> _lineChip = {};
  final Map<String, String> _lineNote = {};
  /// Ảnh chụp tại dòng (chỉ để hiện tại dòng; gửi lên vẫn là ảnh của thao tác).
  final Map<String, List<Photo>> _linePhotos = {};
  String? _reasonChip;
  String _reasonNote = '';
  /// Bước 8, 11: phần lý do chỉ mở khi máy chủ từ chối vì vị trí.
  bool _showReason = false;

  final Set<String> _uploading = {};
  String? _photoNote;
  bool _submitted = false;

  final Map<String, GlobalKey> _keys = {};
  final GlobalKey _generalKey = GlobalKey();

  ActionSpec get spec => widget.spec;
  RequestDetail get d => widget.detail;
  GlobalKey _k(String field) => _keys.putIfAbsent(field, GlobalKey.new);
  String? _err(String field) => _issues.where((i) => i.field == field).firstOrNull?.message;
  List<FormIssue> get _general => _issues.where((i) => i.field == null || i.field == F.doc).toList();

  @override
  void initState() {
    super.initState();
    widget.initialLines?.forEach((id, e) {
      if (_s.lines.containsKey(id)) _s.lines[id] = LineEntry(e.qty, e.reason);
    });
    for (final e in _s.lines.entries) {
      _qtyCtl[e.key] = TextEditingController(text: formatInput(e.value.qty));
      if (e.value.qty != _ref[e.key]) _open.add(e.key);
    }
    if (spec.name == 'schedule') _initSchedule();
    if (widget.initialIssues.isNotEmpty) {
      _showReason = widget.initialIssues.any((i) => i.field == F.reason);
      WidgetsBinding.instance.addPostFrameCallback((_) => _showIssues(widget.initialIssues, fromServer: true));
    }
    if (spec.reason == Need.required) _showReason = true;
    // Đang ở màn nhập của đơn này: nhắc việc của đơn khác không chen vào (PushListener).
    WidgetsBinding.instance.addPostFrameCallback((_) => FormFocus.enter(d.job.id));
    WidgetsBinding.instance.addObserver(this);
    _locate();
  }

  /// Quay về từ phần cài đặt (bật Định vị, cấp quyền): lấy lại vị trí ngay.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _s.lat == null && !_locating) _locate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final id = d.job.id;
    scheduleMicrotask(() => FormFocus.leave(id));
    for (final c in _qtyCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Vị trí lấy lặng lẽ khi mở màn và gửi kèm thao tác (đợt B không hiện dòng vị trí, không hiện toạ độ).
  Future<LocateResult> _locate() async {
    final r = await LocationService.locate();
    if (!mounted) return r;
    if (r.pos != null || _s.lat == null) {
      _s.lat = r.pos?.lat;
      _s.lng = r.pos?.lng;
    }
    return r;
  }

  bool get _needGps => spec.gps == Need.required && (_s.lat == null || _s.lng == null);

  // ── Kiểm, báo lỗi, cuộn ─────────────────────────────────────────────────────

  /// B7: giao được hàng → màn này gửi cả "đã giao" và "hoàn tất" (bước 18 + 19).
  bool get _combo => deliverWithComplete(spec, d, _s);
  final String _opId2 = uuidV4();

  /// Thiếu vị trí không tính vào "Còn N việc" (1.3.0+22): bấm nút thì ứng dụng tự lấy lại vị trí, không được mới báo.
  List<FormIssue> _check({bool later = false}) =>
      [...checkForm(spec, d, _s).where((i) => i.field != F.gps), if (_combo && !later) ...completeIssues(_s)];

  void _recheck([String? edited]) {
    if (!mounted) return;
    setState(() {
      if (!_checking) return;
      if (edited != null) _serverIssues = _serverIssues.where((i) => i.field != edited).toList();
      _issues = [..._check(), ..._serverIssues];
    });
  }

  void _showIssues(List<FormIssue> issues, {bool fromServer = false}) {
    setState(() {
      _serverIssues = fromServer ? issues : const [];
      _issues = issues;
      _checking = true;
      for (final i in issues) {
        final f = i.field ?? '';
        if (f.startsWith('line:') || f.startsWith('lineReason:')) _open.add(f.substring(f.indexOf(':') + 1));
        if (f == F.reason) _showReason = true;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFirstIssue());
  }

  void _scrollToFirstIssue() {
    if (!mounted || _issues.isEmpty) return;
    final first = _issues.first;
    final c = (first.field == null || first.field == F.doc ? _generalKey : _k(first.field!)).currentContext ?? _generalKey.currentContext;
    if (c == null) return;
    Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), curve: Curves.easeOut, alignment: 0.1);
  }

  /// Việc còn thiếu, gọi ngắn ("chụp ảnh hàng") — cho dòng "Còn N việc" / "Còn thiếu…".
  String _taskOf(FormIssue i) {
    final f = i.field ?? '';
    if (f == F.choice) return spec.name == 'deliver' ? 'chọn bưu điện nhận đủ hay thiếu' : 'chọn đủ hàng hay thiếu hàng';
    if (f.startsWith('line:') || f.startsWith('lineReason:') || f == F.diff) return 'sửa số hoặc chọn lý do ở mặt hàng thiếu';
    if (f == F.handoverCode) return 'gõ đủ mã 6 số';
    if (f == F.receiverName) return 'ghi tên người nhận';
    if (f == F.pickupTime) return 'chọn giờ';
    if (f == F.reason) return 'chọn lý do';
    if (f == F.busTrip) return 'rút gọn tên chuyến xe';
    if (f == 'photo:goods') return spec.name == 'complete' || spec.name == 'deliver' ? 'chụp hàng tại bưu điện' : 'chụp ảnh hàng';
    if (f == 'photo:receipt') return 'chụp phiếu đã ký';
    if (f == 'photo:damage') return spec.name == 'refuse_handover' ? 'chụp ảnh chỗ hỏng' : 'chụp ảnh chỗ thiếu';
    if (f == 'photo:other') return 'chụp ảnh tại bưu điện';
    if (f == F.photos) return 'chụp ảnh chỗ thiếu';
    return i.message;
  }

  List<String> _tasks(List<FormIssue> issues) => {for (final i in issues) _taskOf(i)}.toList();

  // ── Ảnh ─────────────────────────────────────────────────────────────────────

  Future<void> _takePhoto(String kind, {String? lineId}) async {
    if (_s.photos.length >= PhotoService.maxPerAction) {
      setState(() => _photoNote = photoLimitNote());
      TopNotice.show(photoLimitNote(), color: AppColors.red);
      return;
    }
    final f = await capturePhoto(context);
    if (f == null || !mounted) return;
    final takenAt = DateTime.now();
    // Ảnh hiện ngay, không chờ lấy vị trí (vị trí lấy tiếp ở nền, gửi kèm thao tác).
    if (_s.lat == null && !_locating) unawaited(_locate());
    final kept = await SyncQueue.keepPhoto(f);
    if (!mounted) return;
    final local = Photo('', kind, localPath: kept, takenAt: takenAt, lat: _s.lat, lng: _s.lng);
    setState(() {
      _s.photos.add(local);
      if (lineId != null) _linePhotos.putIfAbsent(lineId, () => []).add(local);
      _uploading.add(kept);
      _photoNote = null;
    });
    _recheck(lineId == null ? F.photo(kind) : F.photos);
    unawaited(_upload(local, lineId));
  }

  Future<void> _upload(Photo local, String? lineId) async {
    final kept = local.localPath!;
    try {
      final urls = await ref.read(xecaApiProvider).upload([File(kept)]);
      if (!mounted || _submitted) return;
      final i = _s.photos.indexOf(local);
      setState(() {
        _uploading.remove(kept);
        if (i >= 0 && urls.isNotEmpty) {
          final up = Photo(urls.first, local.kind, takenAt: local.takenAt, lat: local.lat, lng: local.lng);
          _s.photos[i] = up;
          final lp = lineId == null ? null : _linePhotos[lineId];
          final j = lp?.indexOf(local) ?? -1;
          if (j >= 0) lp![j] = up;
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
          _linePhotos[lineId]?.remove(local);
          _photoNote = 'Ảnh vừa chụp không gửi được — bấm chụp lại';
        }
      });
      _recheck();
    }
  }

  void _removePhoto(Photo p) {
    setState(() {
      _s.photos.remove(p);
      for (final l in _linePhotos.values) {
        l.remove(p);
      }
      if (p.localPath != null) _uploading.remove(p.localPath);
    });
    _recheck();
  }

  // ── Số theo dòng, đủ / thiếu ────────────────────────────────────────────────

  void _setQty(String id, num q, {bool fromText = false}) {
    setState(() {
      _s.lines[id]!.qty = q;
      if (!fromText) _qtyCtl[id]!.text = formatInput(q);
    });
    _recheck(F.line(id));
  }

  void _chooseOk() {
    setState(() {
      _s.goodsChoice = 'ok';
      for (final e in _s.lines.entries) {
        e.value.qty = _ref[e.key] ?? e.value.qty;
        e.value.reason = '';
        _qtyCtl[e.key]!.text = formatInput(e.value.qty);
      }
      _lineChip.clear();
      _lineNote.clear();
    });
    _recheck(F.choice);
  }

  void _chooseShort() {
    // Bước 7: thiếu hàng → sang màn "Báo thiếu hàng" (máy chủ chỉ nhận hàng khi số khớp phiếu).
    if (spec.noDiff) {
      if (d.driverActions.contains('report_pickup_diff') && actionSpecs['report_pickup_diff'] != null) {
        _goReportShortage();
      } else {
        showBlocked(context, const Blocked('máy chủ chưa cho báo thiếu ở đơn này.', 'gọi điều phối XECA để được hướng dẫn.'));
      }
      return;
    }
    setState(() => _s.goodsChoice = 'short');
    _recheck(F.choice);
  }

  void _setLineReason(String id, {String? chip, String? note}) {
    setState(() {
      if (chip != null) _lineChip[id] = chip;
      if (note != null) _lineNote[id] = note;
      _s.lines[id]!.reason = composeReason(_lineChip[id], _lineNote[id] ?? '');
    });
    _recheck(F.lineReason(id));
  }

  void _setReason({String? chip, String? note}) {
    setState(() {
      if (chip != null) _reasonChip = chip;
      if (note != null) _reasonNote = note;
      _s.reason = composeReason(_reasonChip, _reasonNote);
    });
    _recheck(F.reason);
  }

  Future<void> _goReportShortage() async {
    await pushThenLeave(
      context,
      ActionFormScreen(
        spec: actionSpecs['report_pickup_diff']!,
        detail: d,
        initialLines: {for (final e in _s.lines.entries) e.key: LineEntry(e.value.qty, e.value.reason)},
      ),
    );
  }

  // ── Hẹn giờ (bước 4) ────────────────────────────────────────────────────────

  DateTime? _day;
  TimeOfDay? _time;
  static const _times = [TimeOfDay(hour: 7, minute: 0), TimeOfDay(hour: 8, minute: 0), TimeOfDay(hour: 9, minute: 0),
    TimeOfDay(hour: 10, minute: 0), TimeOfDay(hour: 14, minute: 0)];

  DateTime _now() => (widget.clock ?? DateTime.now)();

  void _initSchedule() {
    _day = scheduleInitialDay(d.job.requestedDate, _now());
  }

  void _applySchedule() {
    _s.pickupTime = _day == null || _time == null ? null : DateTime(_day!.year, _day!.month, _day!.day, _time!.hour, _time!.minute);
    _recheck(F.pickupTime);
  }

  Future<void> _otherDay() async {
    final r = pickupPickerRange(_now(), picked: _s.pickupTime, requestedDate: d.job.requestedDate);
    final date = await showDatePicker(context: context, initialDate: r.initial, firstDate: r.first, lastDate: r.last);
    if (date == null || !mounted) return;
    setState(() => _day = DateTime(date.year, date.month, date.day));
    _applySchedule();
  }

  Future<void> _otherTime() async {
    final t = await showTimePicker(context: context, initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0));
    if (t == null || !mounted) return;
    setState(() => _time = t);
    _applySchedule();
  }

  String get _scheduleButton {
    final t = _s.pickupTime;
    if (t == null) return 'Chốt lịch';
    return 'Chốt lịch: ${_hm.format(t)} ${dayWord(t, _now())}';
  }

  // ── Gửi ─────────────────────────────────────────────────────────────────────

  Future<void> _submit({bool later = false}) async {
    if (_busy || _locating) return;
    final issues = _check(later: later);
    if (issues.isNotEmpty) {
      _showIssues(issues);
      return;
    }
    if (_needGps) {
      // Chưa có vị trí: lấy lại ngay lúc bấm; vẫn không được thì báo Vì sao / Bạn làm gì (máy chủ vẫn bắt buộc vị trí).
      setState(() => _locating = true);
      final r = await _locate();
      if (!mounted) return;
      setState(() => _locating = false);
      if (_needGps) {
        await showNoLocation(context, r.fail ?? LocFail.timeout);
        return;
      }
    }
    setState(() {
      _busy = true;
      _issues = const [];
      _serverIssues = const [];
    });
    final clientTime = DateTime.now();
    try {
      if (_s.lat == null) await _locate();
      final ctx = <String, dynamic>{
        'op_id': _opId,
        'client_time': clientTime.toUtc().toIso8601String(),
        'device': await DeviceInfoService.getDeviceId(),
        if (_s.lat != null) 'lat': _s.lat,
        if (_s.lng != null) 'lng': _s.lng,
      };
      final account = TokenStorage.normalize(ref.read(sessionProvider).me?.username ?? '');
      final background = _uploading.isNotEmpty;
      if (background) _submitted = true;
      // B7: gộp thì ảnh phiếu thuộc "hoàn tất"; "chụp sau" thì chỉ gửi "đã giao" (ảnh phiếu nếu có vẫn đi theo "đã giao").
      final combo = _combo && !later;
      final input = buildInput(spec, d, _s);
      if (combo && input['photos'] is List) {
        input['photos'] = [for (final p in input['photos'] as List) if (p['kind'] != 'receipt') p];
        if ((input['photos'] as List).isEmpty) input.remove('photos');
      }
      final item = QueueItem(
        id: _opId, account: account, requestId: d.job.id, requestCode: d.job.code,
        action: spec.name, title: spec.title, input: input,
        pendingPhotos: [
          for (final p in _s.photos.where((p) => p.isLocal && !(combo && p.kind == 'receipt'))) {'path': p.localPath, 'kind': p.kind, ...p.meta()},
        ],
        ctx: ctx, createdAt: clientTime,
      );
      // "Hoàn tất" chỉ gửi sau khi "đã giao" được ghi nhận (hàng đợi giữ thứ tự, dependsOn); ảnh có bản chép riêng.
      final second = combo ? await _completeItem(account, ctx, clientTime) : null;
      final SubmitResult result;
      var completeRefused = false;
      if (background) {
        // Ảnh còn đang tải: không bắt tài xế chờ — thao tác vào hàng chờ cùng ảnh, gửi ở nền.
        await SyncQueue.instance.enqueue(item);
        if (second != null) await SyncQueue.instance.enqueue(second);
        result = SubmitResult.queued;
      } else {
        final r1 = await SyncQueue.instance.submit(item, expectedVersion: d.version);
        var r = r1;
        if (second != null) {
          if (r1 == SubmitResult.queued) {
            await SyncQueue.instance.enqueue(second);
          } else {
            try {
              r = await SyncQueue.instance.submit(second);
            } on ApiException catch (e) {
              // "Đã giao" được ghi nhận, "hoàn tất" bị từ chối → về "chụp sau": đơn ở "Cần làm ngay" với nút "Chụp phiếu, hoàn tất".
              completeRefused = true;
              TopNotice.show('Đã lưu phần đã giao. Chưa hoàn tất được: ${e.details.isEmpty ? e.message : serverIssue(e.details.first, d).message}',
                  color: AppColors.red);
            }
          }
        }
        result = r;
      }
      if (!mounted) return;
      _done(result == SubmitResult.queued, photosInBackground: background, action: combo && !completeRefused ? 'complete' : null);
    } on ApiException catch (e) {
      if (!mounted) return;
      await _onApiError(e);
    } catch (e) {
      if (mounted) _showIssues([const FormIssue(null, kNotSent)], fromServer: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onApiError(ApiException e) async {
    final blocked = blockedOfCode(e.code) ?? e.details.map(blockedOfMessage).whereType<Blocked>().firstOrNull;
    if (blocked != null) {
      await showBlocked(context, blocked);
      if (!mounted) return;
      if (blocked.then == BlockedThen.reload) Navigator.of(context).pop(true);
      if (blocked.then == BlockedThen.toList) Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }
    _showIssues(e.details.isEmpty ? [FormIssue(null, e.message)] : e.details.map((m) => serverIssue(m, d)).toList(), fromServer: true);
  }

  Future<QueueItem> _completeItem(String account, Map<String, dynamic> ctx, DateTime clientTime) async {
    final mine = _s.photos.where((p) => p.kind == 'receipt' || p.kind == 'goods').toList();
    return QueueItem(
      id: _opId2, account: account, requestId: d.job.id, requestCode: d.job.code, action: 'complete',
      title: actionSpecs['complete']!.title,
      input: {if (mine.any((p) => !p.isLocal)) 'photos': [for (final p in mine.where((p) => !p.isLocal)) p.toJson()]},
      pendingPhotos: [
        for (final p in mine.where((p) => p.isLocal)) {'path': await SyncQueue.keepPhoto(File(p.localPath!)), 'kind': p.kind, ...p.meta()},
      ],
      ctx: {...ctx, 'op_id': _opId2}, createdAt: clientTime.add(const Duration(milliseconds: 1)), dependsOn: _opId,
    );
  }

  void _done(bool queued, {bool photosInBackground = false, String? action}) {
    if (spec.name == 'request_handover') {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => HandoverScreen(requestId: d.job.id, initial: d, sentAt: DateTime.now(), code: _s.shownHandoverCode)),
        result: true,
      );
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
          builder: (_) => DoneScreen(action: action ?? spec.name, detail: d, queued: queued, photosInBackground: photosInBackground)),
      result: true,
    );
  }

  // ── Giao diện ───────────────────────────────────────────────────────────────

  int _n = 0;
  Widget _step(String title) => StepTitle('${++_n}. $title');

  @override
  Widget build(BuildContext context) {
    _n = 0;
    final local = _check();
    final tasks = _tasks(local);
    final missing = _checking && _issues.isNotEmpty ? _tasks(_issues) : const <String>[];
    final danger = spec.danger;
    return PopScope(
      canPop: !_guardBack || !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmDiscard(context) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
      appBar: AppBar(
        title: BarTitle(screenTitle(spec)),
        actions: const [Padding(padding: EdgeInsets.only(right: 8), child: Center(child: AccountBadge()))],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const OfflineStrip(),
            ..._intro(),
            ..._sections(),
            if (_photoNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_photoNote!, style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: const Color(0xFF8A5A00))),
              ),
            if (_general.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                key: _generalKey,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.tintRed, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final e in _general) Text(e.message, style: AppTheme.manrope(size: 16, weight: FontWeight.w700, color: const Color(0xFFB42318))),
                ]),
              ),
            ] else
              SizedBox(key: _generalKey, height: 0),
            ..._outro(),
          ],
        ),
      ),
      bottomNavigationBar: BottomBar(
        label: spec.name == 'schedule' ? _scheduleButton : (_combo ? 'Đã giao xong, hoàn tất đơn' : _buttonOf(spec)),
        onPressed: _submit,
        busy: _busy || _locating,
        danger: danger,
        status: tasks.isEmpty ? null : (tasks.length == 1 ? 'Còn 1 việc: ${tasks.first}' : 'Còn ${tasks.length} việc ở trên'),
        missing: missing.isEmpty ? null : 'Còn thiếu ${missing.length} việc: ${missing.join('; ')}.',
        onMissingTap: _scrollToFirstIssue,
        link: _linkLabel,
        onLink: _linkLabel == null ? null : _openLink,
        secondary: spec.name == 'refuse_handover' ? 'Quay lại nhận hàng' : null,
        onSecondary: spec.name == 'refuse_handover' ? () => Navigator.of(context).maybePop() : null,
        footnote: spec.name == 'deliver' ? 'Xong, bạn mang liên phiếu giấy về nộp cho kho ${partnerName(d.job)}.' : null,
        busyLabel: _locating ? 'Đang lấy vị trí…' : null,
      ),
    ));
  }

  /// Màn hỏi "Bỏ phần đã nhập?" khi bấm quay lại (1.3.0+22).
  bool get _guardBack => const ['deliver', 'delivery_failed', 'refuse_handover'].contains(spec.name);

  /// Tài xế đã nhập gì đó ở màn này (chọn, gõ chữ, sửa số, chụp ảnh).
  bool get _dirty =>
      !_submitted &&
      (_s.photos.isNotEmpty ||
          _s.goodsChoice != null ||
          _s.receiverName.trim().isNotEmpty ||
          _s.reason.trim().isNotEmpty ||
          _reasonChip != null ||
          _reasonNote.trim().isNotEmpty ||
          _lineChip.values.any((c) => c != null) ||
          _lineNote.values.any((n) => n.trim().isNotEmpty) ||
          _s.lines.entries.any((e) => e.value.qty != (_ref[e.key] ?? e.value.qty)));

  /// Lối rẽ (chữ đỏ) trên nút chính: chỉ hiện khi máy chủ cho làm.
  String? get _linkLabel => switch (spec.name) {
        'receive_handover' when d.driverActions.contains('refuse_handover') => 'Hàng hỏng nặng, không nhận',
        'deliver' when d.driverActions.contains('delivery_failed') => 'Không giao được (đóng cửa, không có người)',
        _ => null,
      };

  Future<void> _openLink() async {
    final next = spec.name == 'receive_handover' ? 'refuse_handover' : 'delivery_failed';
    final s = actionSpecs[next];
    if (s == null) return;
    await pushThenLeave(context, ActionFormScreen(spec: s, detail: d));
  }

  String get _tail => splitCode(d.job.code).tail;

  List<Widget> _intro() {
    final g = summaryOf(d.job, cached: d);
    final ps = productsOf(d.lines);
    switch (spec.name) {
      case 'pick_up':
        return [
          _lead('Đơn $_tail. Đếm hàng cùng thủ kho rồi làm 2 việc dưới đây.'),
          _goodsCard(ps, footer: 'Kho đã xuất', footerValue: d.job.totalWeight == null ? null : '${formatQty(d.job.totalWeight)} kg'),
        ];
      case 'report_pickup_diff':
        return [_lead('Số đã điền sẵn theo phiếu. Chỉ sửa mặt hàng bị thiếu.')];
      case 'receive_handover':
        final t = DateTime.tryParse(d.job.pickupTime ?? '')?.toLocal();
        return [
          FlowCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Nhận từ', style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: AppColors.secondary)),
              Text('Tài xế XECA, ${stationName(d.job)}', style: AppTheme.sora(size: 19)),
              Text('Đơn $_tail${t == null ? '' : ' · hẹn ${_hm.format(t)} ${dayWord(t, DateTime.now())}'}',
                  style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
            ]),
          ),
          const SizedBox(height: 12),
          _goodsCard(ps, footer: 'Tài xế XECA đang chờ', footerValue: d.job.totalWeight == null ? null : '${formatQty(d.job.totalWeight)} kg'),
        ];
      case 'deliver':
        final post = d.job.drop;
        return [
          PlaceBlock(
            label: 'Giao tại',
            name: postName(post),
            sub: [if (post.contactName != null) 'Người nhận: ${post.contactName}', if (post.address != null) post.address!].join(' · '),
            directions: () => openDirections(post.name, post.address),
            callLabel: 'Gọi người nhận',
            phone: post.contactPhone,
          ),
          const SizedBox(height: 12),
          _goodsCard(ps, header: 'Hàng giao', headerValue: g.sizeLine),
        ];
      case 'refuse_handover':
        return [_lead('Đơn $_tail · ${g.sizeLine}')];
      case 'delivery_failed':
        return [_lead('${dropName(d.job)} · đơn $_tail${g.packs == null ? '' : ' · ${g.packs} kiện'}')];
      case 'decline_hn':
        return [_lead('Đơn $_tail. Bạn không nhận thì điều phối sẽ giao việc cho người khác.')];
      case 'schedule':
        final want = DateTime.tryParse(d.job.requestedDate ?? '');
        final title = cardTitle(d.job, g);
        return [
          FlowCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              KindTag(text: kindLabel(d.job), post: d.job.leg == 2),
              const SizedBox(height: 8),
              _titleText(title.head, title.rest),
              const SizedBox(height: 4),
              Text(g.sizeLine, style: AppTheme.manrope(size: 17, weight: FontWeight.w800)),
              if (want != null) Text('Kho tổng muốn hàng đi ngày ${_dm.format(want)}', style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
            ]),
          ),
        ];
      case 'request_handover' || 'request_stock_in':
        return [
          _lead(spec.name == 'request_handover'
              ? 'Máy chủ cần thêm lý do mới ghi nhận bạn đã tới bến. Chọn lý do rồi bấm "Gửi lại".'
              : 'Máy chủ cần thêm lý do mới ghi nhận bạn đã về tới kho. Chọn lý do rồi bấm "Gửi lại".'),
        ];
      case 'complete':
        return [_lead('${dropName(d.job)} · đơn $_tail. Chụp phiếu đã ký và hàng tại bưu điện để hoàn tất.')];
      default:
        return [if (spec.hint != null) _lead(spec.hint!)];
    }
  }

  List<Widget> _outro() {
    if (spec.name == 'pick_up' && d.doc('tokhai') != null) {
      return [
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.check, color: AppColors.green),
          const SizedBox(width: 8),
          Text('Đã có tờ khai điện tử', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF16794A))),
        ]),
      ];
    }
    if (spec.name == 'report_pickup_diff') {
      return [
        const SizedBox(height: 12),
        Text('Gửi xong, thủ kho sửa lại phiếu cho đúng số. Phiếu sửa xong, điện thoại báo và bạn quay lại bấm xác nhận nhận hàng.',
            style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
      ];
    }
    if (spec.name == 'refuse_handover') {
      return [
        const SizedBox(height: 16),
        FlowCard(
          color: AppColors.tintRed,
          child: Text.rich(TextSpan(children: [
            TextSpan(text: 'Bấm từ chối thì hàng ở lại với tài xế XECA. ', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFFB42318))),
            TextSpan(
                text: 'Điều phối sẽ gọi cho hai bên để xử lý. Chỉ thiếu vài món thì bấm "Quay lại nhận hàng" và ghi phần thiếu ở mặt hàng đó.',
                style: AppTheme.manrope(size: 16, color: const Color(0xFFB42318))),
          ])),
        ),
      ];
    }
    if (spec.name == 'delivery_failed') {
      return [
        const SizedBox(height: 12),
        Text('Đơn vẫn nằm trong "Việc của tôi" để bạn giao lại. Kho và điều phối sẽ được báo ngay.',
            style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
      ];
    }
    return const [];
  }

  Widget _lead(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
      );

  Widget _titleText(String head, String? rest) => Text.rich(TextSpan(children: [
        TextSpan(text: head, style: AppTheme.sora(size: 20)),
        if (rest != null) TextSpan(text: ' $rest', style: AppTheme.sora(size: 20, weight: FontWeight.w600, color: AppColors.inkSoft)),
      ]));

  Widget _goodsCard(List<Product> ps, {String? footer, String? footerValue, String? header, String? headerValue}) => FlowCard(
        child: Column(children: [
          if (header != null) GoodsRow(name: header, qty: headerValue ?? '', bold: true),
          for (final p in ps) GoodsRow(name: p.name, qty: qtyUnit(_refOf(p), p.unit)),
          if (footer != null) ...[
            const Divider(height: 16),
            GoodsRow(name: footer, qty: footerValue ?? '', bold: true),
          ],
        ]),
      );

  num _refOf(Product p) => p.lots.fold<num>(0, (a, l) => a + (_ref[l.id] ?? l.qty));

  List<Widget> _sections() {
    final out = <Widget>[];
    switch (spec.name) {
      case 'schedule':
        out.addAll(_scheduleSections());
      case 'pick_up':
        out.addAll(_choiceSection('Hàng có đủ không?'));
        out.addAll(_photoSection('goods', 'Chụp ảnh hàng trên xe', photoButton(spec.name, 'goods')));
      case 'report_pickup_diff':
        out.addAll(_shortageLines());
      case 'receive_handover':
        out.addAll(_choiceSection('Hàng có đủ không?'));
        out.addAll(_photoSection('goods', 'Chụp ảnh hàng', photoButton(spec.name, 'goods')));
        out.add(_step('Gõ mã 6 số tài xế XECA đọc'));
        out.add(_marked(F.handoverCode, CodeInput(
          error: _err(F.handoverCode) != null,
          onChanged: (v) {
            _s.handoverCode = v;
            _recheck(F.handoverCode);
          },
        ), border: false));
      case 'deliver':
        out.addAll(_choiceSection('Bưu điện nhận đủ không?'));
        out.add(_step('Tên người nhận ở bưu điện'));
        out.add(_marked(F.receiverName, TextField(
          key: const Key('receiver-name'),
          style: AppTheme.manrope(size: 17),
          decoration: const InputDecoration(hintText: 'Ví dụ: chị Lan'),
          onChanged: (v) {
            _s.receiverName = v;
            _recheck(F.receiverName);
          },
        ), border: false));
        // B7: ảnh phiếu và ảnh hàng của bước 19 trên cùng màn (giao được hàng). "Bên nhận không ký" giữ nghĩa cũ (no_signature).
        if (_combo) {
          out.addAll(_photoSection('receipt', 'Chụp 3 liên phiếu đã ký', photoButton(spec.name, 'receipt'), doneLabel: 'Đã chụp phiếu đã ký'));
        }
        out.add(CheckboxListTile(
          key: const Key('no-signature'),
          contentPadding: EdgeInsets.zero,
          value: _s.noSignature,
          onChanged: (v) => setState(() => _s.noSignature = v == true),
          title: Text('Bưu điện không ký phiếu (chụp phiếu chưa ký)', style: AppTheme.manrope(size: 16, weight: FontWeight.w700)),
          controlAffinity: ListTileControlAffinity.leading,
        ));
        if (_combo) {
          out.add(Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('btn-later'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(44, 44), alignment: Alignment.centerLeft),
              onPressed: _busy ? null : () => _submit(later: true),
              child: Text('Chưa chụp được phiếu? Lưu phần đã giao, chụp sau',
                  style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.brand)),
            ),
          ));
          out.addAll(_photoSection('goods', 'Chụp hàng tại bưu điện', photoButton(spec.name, 'goods')));
        }
      case 'complete':
        out.addAll(_photoSection('receipt', 'Chụp 3 liên phiếu đã ký', photoButton(spec.name, 'receipt'), doneLabel: 'Đã chụp phiếu đã ký'));
        out.addAll(_photoSection('goods', 'Chụp hàng tại bưu điện', photoButton(spec.name, 'goods')));
      case 'refuse_handover':
        out.addAll(_reasonSection('Vì sao không nhận?'));
        out.addAll(_photoSection('damage', 'Chụp ảnh chỗ hỏng', photoButton(spec.name, 'damage')));
      case 'delivery_failed':
        out.addAll(_reasonSection('Vì sao không giao được?'));
        out.addAll(_photoSection('other', 'Chụp ảnh tại bưu điện', photoButton(spec.name, 'other')));
      case 'decline_hn':
        out.addAll(_reasonSection('Vì sao không nhận được việc này?'));
      case 'request_handover' || 'request_stock_in':
        if (_showReason) out.addAll(_reasonSection('Lý do'));
      default:
        if (spec.reason != Need.none) out.addAll(_reasonSection('Lý do'));
        for (final k in spec.requiredPhotoKinds) {
          out.addAll(_photoSection(k, photoKindLabel[k] ?? 'Ảnh', photoButton(spec.name, k)));
        }
    }
    return out;
  }

  /// Bọc một mục: có lỗi thì viền đỏ và chữ đỏ ngay dưới.
  Widget _marked(String field, Widget child, {bool border = true}) {
    final err = _err(field);
    return Column(
      key: _k(field),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (err == null || !border)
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

  /// Dòng vàng dưới phần giờ khi giờ đang chọn đã qua (1.3.0+21): chỉ nhắc, không chặn nút.
  Widget _pastTimeNote() => Container(
        key: const Key('past-time-note'),
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.schedule, size: 20, color: Color(0xFF8A5A00))),
          const SizedBox(width: 8),
          Expanded(child: Text('Giờ này đã qua. Kiểm tra lại ngày và giờ.',
              style: AppTheme.manrope(size: 16, weight: FontWeight.w700, color: const Color(0xFF8A5A00)))),
        ]),
      );

  Widget _errText(String text) => Padding(
        padding: const EdgeInsets.only(top: 8, left: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.warning_amber_rounded, size: 20, color: Color(0xFFB42318))),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFFB42318)))),
        ]),
      );

  // Đủ / thiếu
  List<Widget> _choiceSection(String title) {
    final post = spec.name == 'deliver';
    final okSub = _s.goodsChoice == 'ok'
        ? 'Bạn xác nhận: ${productsOf(d.lines).map((p) => qtyUnit(_refOf(p), p.unit)).join(', ')}'
        : (post ? 'Bưu điện đã đếm và nhận hết' : 'Nhận đủ cả ${productsOf(d.lines).length} mặt hàng');
    final err = _err(F.choice) != null;
    return [
      _step(title),
      KeyedSubtree(
        key: _k(F.choice),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ChoiceTile(
            key: const Key('btn-all-ok'),
            title: choiceLabels(spec, d).ok,
            subtitle: okSub,
            icon: Icons.check_circle_outline,
            iconColor: AppColors.green,
            selected: _s.goodsChoice == 'ok',
            error: err,
            onTap: _chooseOk,
          ),
          const SizedBox(height: 10),
          ChoiceTile(
            key: const Key('btn-has-diff'),
            title: choiceLabels(spec, d).short,
            subtitle: post
                ? 'Ghi số bưu điện nhận, lý do và chụp ảnh'
                : (spec.name == 'receive_handover' ? 'Ghi số bạn đếm được, lý do và chụp ảnh' : 'Báo cho kho biết mặt hàng nào thiếu'),
            icon: Icons.warning_amber_rounded,
            iconColor: const Color(0xFF8A5A00),
            selected: _s.goodsChoice == 'short',
            error: err,
            onTap: _chooseShort,
          ),
          if (err) _errText(_err(F.choice)!),
        ]),
      ),
      if (_s.goodsChoice == 'short' && !spec.noDiff) ...[
        const SizedBox(height: 12),
        for (final l in d.lines) _lineEditor(l, collapsible: false),
        if (_err(F.diff) != null) KeyedSubtree(key: _k(F.diff), child: _errText(_err(F.diff)!)) else SizedBox(key: _k(F.diff)),
        if (spec.photoOnDiff && hasDiff(spec, d, _s)) ...[
          const SizedBox(height: 4),
          _marked(
            F.photo('damage'),
            PhotoSlot(
              label: photoButton(spec.name, 'damage'),
              count: _s.photos.where((p) => p.kind == 'damage').length,
              doneLabel: 'Đã chụp ảnh chỗ thiếu',
              error: _err(F.photo('damage')) != null,
              onTake: () => _takePhoto('damage'),
            ),
            border: false,
          ),
          _thumbs(_s.photos.where((p) => p.kind == 'damage').toList()),
        ],
      ],
    ];
  }

  // Báo thiếu: dòng gọn "Đủ 180 chai · Sửa số", dòng thiếu mở ra.
  List<Widget> _shortageLines() {
    final diffErr = _err(F.diff);
    final photosErr = _err(F.photos);
    final out = <Widget>[];
    for (final l in d.lines) {
      out.add(_lineEditor(l, collapsible: true));
    }
    out.add(diffErr != null ? KeyedSubtree(key: _k(F.diff), child: _errText(diffErr)) : SizedBox(key: _k(F.diff)));
    out.add(photosErr != null ? KeyedSubtree(key: _k(F.photos), child: _errText(photosErr)) : SizedBox(key: _k(F.photos)));
    return out;
  }

  Widget _lineEditor(ReqLine l, {required bool collapsible}) {
    final r = _ref[l.id] ?? l.qty;
    final e = _s.lines[l.id]!;
    final diff = e.qty != r;
    final open = !collapsible || _open.contains(l.id) || diff;
    final name = lineName(d, l);
    final refWord = switch (spec.name) {
      'receive_handover' => 'Tài xế XECA giao',
      'deliver' => 'Kho xuất',
      _ => 'Kho ghi đã xuất',
    };
    if (!open) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: FlowCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Row(children: [
            const Icon(Icons.check, color: AppColors.green),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: AppTheme.manrope(size: 16, weight: FontWeight.w600)),
                Text('Đủ ${qtyUnit(r, l.unit)}', style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
              ]),
            ),
            TextButton(
              key: Key('edit-line-${l.id}'),
              style: TextButton.styleFrom(minimumSize: const Size(kMinTouch * 2, kMinTouch)),
              onPressed: () => setState(() => _open.add(l.id)),
              child: Text('Sửa số', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: AppColors.brand)),
            ),
          ]),
        ),
      );
    }
    final qtyErr = _err(F.line(l.id));
    final reasonErr = _err(F.lineReason(l.id));
    final perLinePhoto = spec.name == 'report_pickup_diff';
    final lp = _linePhotos[l.id] ?? const <Photo>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FlowCard(
        border: diff ? AppColors.amber : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(name, style: AppTheme.sora(size: 17)),
          if (l.lot != null || l.expiredDate != null)
            Text([if (l.lot != null) 'Lô ${l.lot}', if (l.expiredDate != null) 'hạn dùng ${formatDate(l.expiredDate)}'].join(' · '),
                style: AppTheme.manrope(size: 15, color: AppColors.secondary)),
          const SizedBox(height: 4),
          Text('$refWord ${qtyUnit(r, l.unit)}. Bạn đếm được:', style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
          const SizedBox(height: 6),
          KeyedSubtree(
            key: _k(F.line(l.id)),
            child: QtyField(
              id: l.id,
              controller: _qtyCtl[l.id]!,
              refText: formatInput(r),
              allowDecimal: r != r.roundToDouble(),
              error: qtyErr != null,
              onChanged: (v) {
                final q = qtyFromText(v, r);
                if (q != null) _setQty(l.id, q, fromText: true);
              },
              onMinus: e.qty <= 0 ? null : () => _setQty(l.id, e.qty - 1 < 0 ? 0 : e.qty - 1),
              onPlus: e.qty >= r ? null : () => _setQty(l.id, e.qty + 1 > r ? r : e.qty + 1),
            ),
          ),
          if (qtyErr != null) _errText(qtyErr),
          if (diff && e.qty < r) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: AppColors.tintAmber, borderRadius: BorderRadius.circular(12)),
              child: Text('Thiếu ${qtyUnit(r - e.qty, l.unit)}', style: AppTheme.manrope(size: 16, weight: FontWeight.w800, color: const Color(0xFF7A4A00))),
            ),
            const SizedBox(height: 12),
            Text('Vì sao thiếu?', style: AppTheme.manrope(size: 16, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            KeyedSubtree(
              key: _k(F.lineReason(l.id)),
              child: ReasonChips(
                options: lineReasons(spec.name),
                value: _lineChip[l.id],
                error: reasonErr != null,
                onChanged: (c) => _setLineReason(l.id, chip: c),
              ),
            ),
            if (_lineChip[l.id] != null) ...[
              const SizedBox(height: 8),
              TextField(
                style: AppTheme.manrope(size: 16),
                decoration: const InputDecoration(hintText: 'Ghi thêm nếu cần'),
                onChanged: (v) => _setLineReason(l.id, note: v),
              ),
            ],
            if (reasonErr != null) _errText(reasonErr),
            if (perLinePhoto) ...[
              const SizedBox(height: 12),
              PhotoSlot(
                key: Key('line-photo-${l.id}'),
                label: photoButton(spec.name, 'damage'),
                doneLabel: 'Đã chụp ảnh chỗ thiếu',
                count: lp.length,
                error: _err(F.photos) != null && _s.photos.isEmpty,
                uploading: lp.any((p) => p.localPath != null && _uploading.contains(p.localPath)),
                onTake: () => _takePhoto('damage', lineId: l.id),
              ),
              _thumbs(lp),
            ],
          ],
        ]),
      ),
    );
  }

  List<Widget> _photoSection(String kind, String title, String label, {String? doneLabel}) {
    final ps = _s.photos.where((p) => p.kind == kind).toList();
    final field = F.photo(kind);
    return [
      _step(title),
      _marked(
        field,
        PhotoSlot(
          key: Key('photo-$kind'),
          label: label,
          doneLabel: doneLabel,
          count: ps.length,
          error: _err(field) != null,
          uploading: ps.any((p) => p.localPath != null && _uploading.contains(p.localPath)),
          onTake: () => _takePhoto(kind),
        ),
        border: false,
      ),
      if (ps.any((p) => p.localPath != null && _uploading.contains(p.localPath)))
        SizedBox(key: Key('photo-uploading-note-$kind'), height: 0),
      _thumbs(ps),
    ];
  }

  Widget _thumbs(List<Photo> ps) => PhotoThumbs(photos: ps, onRemove: _removePhoto);

  List<Widget> _reasonSection(String title) {
    final err = _err(F.reason);
    return [
      _step(title),
      KeyedSubtree(
        key: _k(F.reason),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ReasonChips(options: actionReasons(spec.name), value: _reasonChip, error: err != null, onChanged: (c) => _setReason(chip: c)),
          const SizedBox(height: 10),
          TextField(
            key: const Key('reason-note'),
            style: AppTheme.manrope(size: 16),
            decoration: const InputDecoration(hintText: 'Ghi thêm nếu cần'),
            onChanged: (v) => _setReason(note: v),
          ),
          if (err != null) _errText(err),
        ]),
      ),
    ];
  }

  List<Widget> _scheduleSections() {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final otherDay = _day != null && _day != today && _day != tomorrow;
    final otherTime = _time != null && !_times.contains(_time);
    final timeErr = _err(F.pickupTime);
    return [
      _step('Bạn có mặt ở ${stationName(d.job)} ngày nào?'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        ChoicePill(text: 'Hôm nay ${_dm.format(today)}', selected: _day == today, onTap: () {
          setState(() => _day = today);
          _applySchedule();
        }),
        ChoicePill(text: 'Ngày mai ${_dm.format(tomorrow)}', selected: _day == tomorrow, onTap: () {
          setState(() => _day = tomorrow);
          _applySchedule();
        }),
        ChoicePill(text: otherDay ? 'Ngày ${_dm.format(_day!)}' : 'Ngày khác', selected: otherDay, onTap: _otherDay),
      ]),
      _step('Lúc mấy giờ?'),
      KeyedSubtree(
        key: _k(F.pickupTime),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final t in _times)
              ChoicePill(
                key: Key('time-${t.hour}'),
                text: '${t.hour.toString().padLeft(2, '0')}:00',
                selected: _time == t,
                error: timeErr != null,
                onTap: () {
                  setState(() => _time = t);
                  _applySchedule();
                },
              ),
            ChoicePill(text: otherTime ? _time!.format(context) : 'Giờ khác', selected: otherTime, error: timeErr != null, onTap: _otherTime),
          ]),
          if (timeErr != null) _errText(timeErr),
          if (timeErr == null && pickupTimePassed(_s.pickupTime, now)) _pastTimeNote(),
        ]),
      ),
      _step('Chuyến xe khách (nếu đã biết)'),
      _marked(F.busTrip, TextField(
        maxLength: 50,
        style: AppTheme.manrope(size: 16),
        decoration: const InputDecoration(hintText: 'Ví dụ: xe 21:00 đi Vinh'),
        onChanged: (v) {
          _s.busTrip = v;
          _recheck(F.busTrip);
        },
      ), border: false),
      Text('Chốt xong, tài xế XECA và kho tổng thấy giờ này để chuẩn bị hàng. Cần đổi giờ thì gọi điều phối.',
          style: AppTheme.manrope(size: 15, color: AppColors.inkSoft)),
    ];
  }
}

String formatInput(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Dòng lỗi ngay trên nút (giữ cho kiểm thử cũ): lỗi đầu tiên, kèm "và N lỗi khác".
String errorSummary(List<FormIssue> issues) =>
    issues.length > 1 ? '${issues.first.message} (và ${issues.length - 1} lỗi khác)' : issues.first.message;
