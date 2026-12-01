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
import '../../widgets/ui_kit.dart';
import 'job_detail_screen.dart' show absoluteUrl;

/// Form thao tác dùng chung, cấu hình theo [ActionSpec] (SPEC app tài xế §4.4).
/// Trả `true` khi server đã ghi nhận (hoặc trạng thái đã đổi → cần tải lại chi tiết).
class ActionFormScreen extends ConsumerStatefulWidget {
  const ActionFormScreen({super.key, required this.spec, required this.detail});
  final ActionSpec spec;
  final RequestDetail detail;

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
  int _uploading = 0;
  List<String> _errors = const [];

  ActionSpec get spec => widget.spec;

  @override
  void initState() {
    super.initState();
    _locate();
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
  }

  /// Chụp → giữ bản sao trong thư mục app → thử tải lên. Không có mạng thì giữ ảnh trên máy,
  /// tải lên khi đồng bộ (SPEC app §4.8).
  Future<void> _takePhoto(String kind) async {
    if (_s.photos.length >= PhotoService.maxPerAction) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tối đa ${PhotoService.maxPerAction} ảnh mỗi thao tác — xoá bớt ảnh trước khi chụp thêm')));
      return;
    }
    final f = await PhotoService.capture();
    if (f == null || !mounted) return;
    // Thời điểm + toạ độ lúc chụp (YCBS-01 §12.4): vị trí đã lấy khi mở form, lấy lại nếu chưa có.
    final takenAt = DateTime.now();
    if (_s.lat == null) await _locate();
    if (!mounted) return;
    final lat = _s.lat, lng = _s.lng;
    final kept = await SyncQueue.keepPhoto(f);
    if (!mounted) return;
    setState(() => _uploading++);
    try {
      final urls = await ref.read(xecaApiProvider).upload([File(kept)]);
      await File(kept).delete();
      if (!mounted) return;
      setState(() => _s.photos.addAll(urls.map((u) => Photo(u, kind, takenAt: takenAt, lat: lat, lng: lng))));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'NETWORK') {
        setState(() => _s.photos.add(Photo('', kind, localPath: kept, takenAt: takenAt, lat: lat, lng: lng)));
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chưa có mạng — ảnh sẽ tải lên khi đồng bộ')));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Tải ảnh lỗi: ${e.message}')));
      }
    } finally {
      if (mounted) setState(() => _uploading--);
    }
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final init = _s.pickupTime ?? now.add(const Duration(hours: 5));
    final date = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(init));
    if (time == null) return;
    setState(() => _s.pickupTime = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _submit() async {
    final errors = validateForm(spec, widget.detail, _s);
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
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
      _errors = const [];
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
      // Ghi vào hàng đợi rồi gửi ngay; có mạng thì như cũ, mất mạng thì đồng bộ sau (SPEC app §4.8).
      final result = await SyncQueue.instance.submit(
        QueueItem(
          id: _opId, account: account, requestId: widget.detail.job.id, requestCode: widget.detail.job.code,
          action: spec.name, title: spec.title, input: buildInput(spec, widget.detail, _s),
          pendingPhotos: [for (final p in _s.photos.where((p) => p.isLocal)) {'path': p.localPath, 'kind': p.kind, ...p.meta()}],
          ctx: ctx, createdAt: clientTime,
        ),
        expectedVersion: widget.detail.version,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result == SubmitResult.sent
            ? 'Đã ghi nhận: ${spec.title}'
            : 'Đã ghi nhận ${spec.title} — sẽ đồng bộ khi có mạng'),
      ));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'VERSION_CONFLICT' || e.code == 'INVALID_TRANSITION' || e.code == 'NOT_FOUND') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _errors = [e.message, ...e.details]);
    } catch (e) {
      if (mounted) setState(() => _errors = ['Không gửi được: $e']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          Text('${d.job.code} · B${spec.step}', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
          if (spec.hint != null) ...[
            const SizedBox(height: 8),
            AppCard(child: Text(spec.hint!, style: AppTheme.manrope(size: 14))),
          ],
          if (_docLabel(d) != null) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Row(children: [
                const Icon(Icons.description_outlined, color: AppColors.brand),
                const SizedBox(width: 8),
                Expanded(child: Text(_docLabel(d)!, style: AppTheme.manrope(size: 15, weight: FontWeight.w700))),
              ]),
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
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(_s.pickupTime == null ? 'Chọn ngày giờ nhận tại bến' : formatDateTime(_s.pickupTime)),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: _pickTime,
            ),
          ],
          // YCBS-03 Gói C: số kiện — máy chủ quyết định có ô này hay không (detail.packs.modes).
          if (packsMode(spec, d) != null) ...[const SizedBox(height: 16), _packsCard(d)],
          if (showLines(spec, d, _s)) ...[
            const SizedBox(height: 16),
            Text(
              spec.lineMode == LineMode.exact ? 'Đối chiếu danh mục (đúng lô, đúng số)' : 'Số thực tế từng dòng',
              style: AppTheme.sora(size: 15),
            ),
            const SizedBox(height: 8),
            for (final l in d.lines) _lineRow(l),
          ],
          if (spec.keeper) ...[
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Tên thủ kho BTCOM xác nhận',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
              onChanged: (v) => _s.keeperName = v,
            ),
          ],
          if (spec.receiverName) ...[
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Tên người nhận (VNPOST)',
                prefixIcon: Icon(Icons.person_outline),
              ),
              onChanged: (v) => _s.receiverName = v,
            ),
          ],
          if (spec.handoverCode) ...[
            const SizedBox(height: 16),
            TextField(
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: 'Mã bàn giao (6 số, do tài xế XECA đọc)',
                prefixIcon: Icon(Icons.pin_outlined),
              ),
              onChanged: (v) => _s.handoverCode = v.trim(),
            ),
          ],
          if (spec.busTrip) ...[
            const SizedBox(height: 16),
            TextField(
              maxLength: 50,
              decoration: const InputDecoration(
                labelText: 'Chuyến xe khách (nếu đã biết)',
                prefixIcon: Icon(Icons.directions_bus_outlined),
              ),
              onChanged: (v) => _s.busTrip = v,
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
          if (spec.reason != Need.none || packsMismatch(spec, d, _s)) ...[
            const SizedBox(height: 16),
            TextField(
              maxLines: 2,
              decoration: InputDecoration(
                labelText: spec.reason == Need.required || packsMismatch(spec, d, _s) ? 'Lý do (bắt buộc)' : 'Lý do / ghi chú (nếu có)',
              ),
              onChanged: (v) => _s.reason = v,
            ),
          ],
          if (spec.allowPhotos || spec.photoOnDiff) ...[const SizedBox(height: 16), _photos()],
          const SizedBox(height: 16),
          _gpsRow(),
          if (_errors.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.tintRed, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final e in _errors) Text('• $e', style: AppTheme.manrope(size: 14, color: AppColors.red)),
                ],
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Người thao tác luôn hiện rõ — tránh làm nhầm tài khoản khi máy lưu nhiều tài khoản (SPEC §4.6).
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Thực hiện với tư cách ${ref.watch(sessionProvider).me?.username ?? ''}',
                  textAlign: TextAlign.center,
                  style: AppTheme.manrope(size: 13, color: AppColors.secondary),
                ),
              ),
              FilledButton(
                style: spec.danger ? FilledButton.styleFrom(backgroundColor: AppColors.red) : null,
                onPressed: _busy || _uploading > 0 ? null : _submit,
                child: _busy
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_uploading > 0 ? 'Đang tải ảnh…' : spec.button),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Số chứng từ để đối chiếu với bản giấy: tờ khai (b7, b9), phiếu xuất kho PX (b17).
  String? _docLabel(RequestDetail d) {
    if (spec.step == 7 || spec.name == 'receive_handover') {
      final tk = d.doc('tokhai');
      return tk == null ? (spec.name == 'pick_up' ? 'Chưa có tờ khai — chờ thủ kho in trên Lilog' : null) : 'Tờ khai số ${tk.no}';
    }
    if (spec.step == 17) {
      final px = d.doc('px');
      return px == null ? null : 'Phiếu xuất kho số ${px.no}';
    }
    return null;
  }

  /// YCBS-03 Gói C: số kiện phải nhận và ô số kiện thực nhận / thực giao.
  Widget _packsCard(RequestDetail d) {
    final p = d.packs!;
    final quick = packsMode(spec, d) == 'quick';
    final label = spec.name == 'deliver' ? 'Số kiện thực giao' : 'Số kiện thực nhận';
    final mismatch = packsMismatch(spec, d, _s);
    final match = quick && p.expected != null && _s.packsReceived == p.expected;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.inventory_2_outlined, color: AppColors.brand),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              p.expected == null
                  ? (quick ? 'Chưa có tổng số kiện thực giao — nhập số từng dòng' : 'Số kiện (nếu có)')
                  : 'Phải nhận: ${p.expected} kiện',
              style: AppTheme.manrope(size: 15, weight: FontWeight.w700),
            ),
          ),
        ]),
        Text(
          'Số kiện Lilog: ${p.totalText.isEmpty ? '—' : p.totalText}${p.missing.isNotEmpty ? ' · ${p.missingText}: ${p.missing.join(', ')}' : ''}',
          style: AppTheme.manrope(size: 13, color: AppColors.secondary),
        ),
        const SizedBox(height: 8),
        TextField(
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: quick && p.expected != null ? '$label (đếm kiện)' : '$label (nếu có)', prefixIcon: const Icon(Icons.tag)),
          onChanged: (v) => setState(() {
            _s.packsReceived = int.tryParse(v.trim());
            // Khớp kiện: số từng dòng về đúng số phải nhận (hệ thống tự ghi), bỏ số đã sửa trước đó.
            if (quick && p.expected != null && _s.packsReceived == p.expected) {
              referenceQty(spec, d).forEach((id, q) => _s.lines[id] = LineEntry(q));
            }
          }),
        ),
        if (match)
          Text('Khớp số kiện — số từng dòng tự ghi bằng số phải nhận.', style: AppTheme.manrope(size: 13, color: AppColors.secondary)),
        if (mismatch && spec.name == 'pick_up')
          Text('Lệch số kiện — không xác nhận. Bấm "Báo chênh lệch" để thủ kho điều chỉnh trên Lilog.',
              style: AppTheme.manrope(size: 13, color: AppColors.red)),
        if (mismatch && spec.name != 'pick_up')
          Text('Lệch số kiện — nhập lý do, chụp ảnh và nhập số thực nhận từng dòng để lập biên bản chênh lệch.',
              style: AppTheme.manrope(size: 13, color: AppColors.red)),
      ]),
    );
  }

  Widget _lineRow(ReqLine l) {
    final ref = _ref[l.id] ?? l.qty;
    final entry = _s.lines[l.id];
    final diff = entry != null && entry.qty != ref;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${l.productCode} · ${l.productName}', style: AppTheme.manrope(size: 14, weight: FontWeight.w700)),
            Text(
              [
                'Tham chiếu: ${formatQty(ref)} ${l.unit ?? ''}',
                if (l.lot != null) 'Lô ${l.lot}',
                if (l.expiredDate != null) 'HSD ${formatDate(l.expiredDate)}',
              ].join(' · '),
              style: AppTheme.manrope(size: 13, color: AppColors.secondary),
            ),
            if (spec.lineMode == LineMode.editable && entry != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Thực tế:'),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: TextFormField(
                      initialValue: formatInput(entry.qty),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (v) => setState(() => entry.qty = num.tryParse(v.replaceAll(',', '.')) ?? -1),
                    ),
                  ),
                ],
              ),
              if (diff)
                TextFormField(
                  initialValue: entry.reason,
                  decoration: const InputDecoration(labelText: 'Lý do chênh lệch'),
                  onChanged: (v) => entry.reason = v,
                ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ảnh', style: AppTheme.sora(size: 15)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final k in kinds)
              OutlinedButton.icon(
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text('${photoKindLabel[k]}${spec.requiredPhotoKinds.contains(k) ? ' *' : ''}'),
                onPressed: () => _takePhoto(k),
              ),
          ],
        ),
        if (_uploading > 0) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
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
                          ? Image.file(File(p.localPath!), width: 88, height: 88, fit: BoxFit.cover)
                          : Image.network(
                              absoluteUrl(p.url),
                              width: 88,
                              height: 88,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(width: 88, height: 88, color: AppColors.tintGrey),
                            ),
                    ),
                    if (p.isLocal)
                      const Positioned(right: 4, bottom: 4, child: Icon(Icons.cloud_off, size: 16, color: Colors.white)),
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
                        onTap: () => setState(() => _s.photos.remove(p)),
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

  Widget _gpsRow() {
    final has = _s.lat != null;
    return Row(
      children: [
        Icon(
          has ? Icons.my_location : Icons.location_disabled,
          size: 18,
          color: has ? AppColors.green : AppColors.amber,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            _gpsBusy
                ? 'Đang lấy vị trí…'
                : has
                ? 'Vị trí: ${_s.lat!.toStringAsFixed(5)}, ${_s.lng!.toStringAsFixed(5)}'
                : spec.gps == Need.required
                ? 'Chưa có vị trí — bắt buộc ở bước này, bật GPS rồi bấm lấy lại'
                : 'Chưa có vị trí (không bắt buộc; ngoài phạm vi thì ghi lý do)',
            style: AppTheme.manrope(size: 13, color: AppColors.secondary),
          ),
        ),
        TextButton(onPressed: _gpsBusy ? null : _locate, child: const Text('Lấy lại')),
      ],
    );
  }
}

String formatInput(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
