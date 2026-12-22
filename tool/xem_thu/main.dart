// Bản XEM THỬ giao diện, không cần máy chủ: ứng dụng thật, máy chủ giả nằm ngay trong máy (dữ liệu mẫu trong bộ nhớ).
// Dùng để chụp màn hình / bấm thử từng màn khi cặp bản thử không chạy. KHÔNG nằm trong bản phát hành (ngoài thư mục lib).
//   flutter run -t tool/xem_thu/main.dart -d <máy ảo>
// Đăng nhập bằng tên bất kỳ (ví dụ "taixe.thu"), mật khẩu bất kỳ. Mã bàn giao của đơn bước 9: 246810.
// Các đơn mẫu: B4 chốt lịch, B7 nhận hàng tại kho tổng, B8 yêu cầu bàn giao, B9 nhận tại bến, B11 yêu cầu nhập kho,
// B18 giao bưu điện, một đơn đang chờ người khác, một đơn đã bàn giao không có biên bản chênh lệch.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:xeca_driver/app.dart';
import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/local_flow.dart';
import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/services/app_info.dart';
import 'package:xeca_driver/services/push_service.dart'; // @moi
import 'package:xeca_driver/utils/sha256.dart';

const _station = {'lat': 20.9620, 'lng': 105.8420}; // điểm bàn giao tại bến Nước Ngầm (mẫu)
const _warehouse = {'lat': 18.6700, 'lng': 105.6800}; // kho Sao Nghệ (mẫu)
const _handoverCode = '246810';

final Map<String, Map<String, dynamic>> _db = {};
int _uploads = 0;

Map<String, dynamic> _cp(int step, String action, String actor, String time, {List<Map>? lines, String? reason}) => {
      'step': step, 'action': action, 'actor': actor, 'client_time': time, 'server_time': time, 'late_sync': false,
      'reason': reason, 'photos': const [], 'lines': lines ?? const [],
    };

List<Map<String, dynamic>> _lines() => [
      {'id': 'l1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 200, 'lot': '0516B', 'expired_date': '2028-05-16'},
      {'id': 'l2', 'product_code': 'ST900', 'product_name': 'Sữa tắm 900ml', 'unit': 'chai', 'qty': 60, 'lot': '0707B', 'expired_date': '2028-07-07'},
      {'id': 'l3', 'product_code': 'NG2L', 'product_name': 'Nước giặt 2 lít', 'unit': 'túi', 'qty': 180, 'lot': '0611A', 'expired_date': '2028-06-11'},
    ];

List<Map> _full() => [for (final l in _lines()) {'request_line': l['id'], 'qty': l['qty']}];

Map<String, dynamic> _order(String id, String code, int leg, String status, List<String> actions,
    {List<Map<String, dynamic>> cps = const [], List<Map> docs = const [], Map? handover}) {
  final hub = {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'};
  return {
    'request': {
      'id': id, 'code': code, 'leg': leg, 'status': status, 'status_text': statusTextOf(status, 'Sao Nghệ'), 'version': 3,
      'pickup': leg == 1
          ? {'name': 'Kho tổng BTCOM', 'address': 'Lô 5, KCN Ngọc Hồi, Hà Nội', 'lat': 20.9200, 'lng': 105.8500}
          : {'name': 'Kho Sao Nghệ', 'address': 'Số 12 đường Lê Lợi, TP Vinh', ..._warehouse},
      'drop_point': leg == 1
          ? {'name': 'Kho Sao Nghệ', 'address': 'Số 12 đường Lê Lợi, TP Vinh', ..._warehouse}
          : {'name': 'Bưu điện Hưng Nguyên', 'address': 'Khối 4, thị trấn Hưng Nguyên', 'lat': 18.6680, 'lng': 105.6300},
      'requested_date': '2026-12-23', 'pickup_time': status == 'confirmed' ? null : '2026-12-23T01:30:00.000Z',
      'hn_arrive_time': '2026-12-23T00:30:00.000Z', 'total_weight': 979.6, 'bus_trip': 'Xe Văn Minh 37B-123.45, 9 giờ', 'meta': {},
    },
    'hub': hub,
    'roles': ['drv_hn', 'drv_sn'],
    'lines': _lines(),
    'checkpoints': cps,
    'documents': docs,
    'driver_actions': actions,
    'counterpart': leg == 1 ? {'name': 'Anh Hùng (Sao Nghệ)', 'phone': null, 'time': '2026-12-23T01:30:00.000Z', 'note': 'Cổng số 2'} : null,
    if (handover != null) 'handover': handover,
    'geo': {'station': _station, 'warehouse': _warehouse, 'radius_m': 500},
  };
}

void _seed() {
  const tk = {'kind': 'tokhai', 'no': 'TK-KV1-261223-00061', 'status': 'issued', 'step': 7};
  final base = [
    _cp(1, 'ingest', 'svc-lilog', '2026-12-22T02:00:00Z'),
    _cp(3, 'confirm', 'vanhanh.saonghe', '2026-12-22T02:20:00Z'),
  ];
  final toB7 = [
    ...base,
    _cp(4, 'schedule', 'taixe.saonghe', '2026-12-22T03:00:00Z'),
    _cp(5, 'assign_hn', 'vanhanh.xeca', '2026-12-22T03:10:00Z'),
    _cp(6, 'accept_hn', 'taixe.xeca', '2026-12-22T03:15:00Z'),
    _cp(7, 'lilog_shipped', 'svc-lilog', '2026-12-22T04:00:00Z'),
  ];
  final toB8 = [...toB7, _cp(7, 'pick_up', 'taixe.xeca', '2026-12-22T04:30:00Z', lines: _full())];
  final toB9 = [...toB8, _cp(8, 'request_handover', 'taixe.xeca', '2026-12-22T05:30:00Z')];
  final toB10 = [...toB9, _cp(9, 'receive_handover', 'taixe.saonghe', '2026-12-22T05:45:00Z', lines: _full())];
  final toB11 = [...toB10, _cp(10, 'start_transit', 'taixe.saonghe', '2026-12-22T06:00:00Z')];
  for (final o in [
    _order('d4', 'KV1-261223-00064', 1, 'confirmed', ['schedule'], cps: base),
    _order('d7', 'KV1-261223-00061', 1, 'hn_accepted', ['pick_up', 'report_pickup_diff'], cps: toB7, docs: [tk]),
    _order('d8', 'KV1-261223-00062', 1, 'picked_up', ['request_handover'], cps: toB8, docs: [tk], handover: {'code': _handoverCode}),
    _order('d9', 'KV1-261223-00063', 1, 'awaiting_handover', ['receive_handover'], cps: toB9, docs: [tk],
        handover: {'hash': sha256Hex('$_handoverCode|d9')}),
    _order('d11', 'KV1-261223-00065', 1, 'in_transit', ['request_stock_in'], cps: toB11, docs: [tk]),
    _order('d18', 'KV2-261223-00021', 2, 'shipped', ['deliver', 'delivery_failed'], cps: [
      _cp(14, 'ingest', 'svc-lilog', '2026-12-22T02:00:00Z'),
      _cp(15, 'confirm', 'vanhanh.saonghe', '2026-12-22T02:20:00Z'),
      _cp(16, 'assign_trip', 'vanhanh.saonghe', '2026-12-22T02:40:00Z'),
      _cp(17, 'print_px', 'vanhanh.saonghe', '2026-12-22T03:00:00Z'),
      _cp(17, 'receive_px', 'taixe.saonghe', '2026-12-22T03:10:00Z'),
      _cp(17, 'ship', 'taixe.saonghe', '2026-12-22T03:30:00Z', lines: _full()),
    ], docs: [{'kind': 'px', 'no': 'PX-261223-0007', 'status': 'received_by_driver', 'step': 17}]),
    // Chưa tới lượt tài khoản này.
    _order('dw', 'KV1-261223-00066', 1, 'scheduled', [], cps: [...base, _cp(4, 'schedule', 'taixe.saonghe', '2026-12-22T03:00:00Z')]),
    // Đã bàn giao tại bến, KHÔNG có biên bản chênh lệch — máy chủ vẫn trả nút "Xác nhận biên bản" (bản cũ hiện nút này).
    _order('dx', 'KV1-261223-00060', 1, 'awaiting_stock_in', ['confirm_diff_report'],
        cps: [...toB11, _cp(11, 'request_stock_in', 'taixe.saonghe', '2026-12-22T09:00:00Z')], docs: [tk]),
  ]) {
    _db[(o['request'] as Map)['id'] as String] = o;
  }
}

http.Response _ok(Object? data) => http.Response(jsonEncode({'data': data, 'error': null, 'meta': {}}), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});
http.Response _fail(String code, [List<String> details = const []]) => http.Response(
    jsonEncode({'data': null, 'error': {'code': 'EXECUTE_ERROR', 'message': code, 'details': details}, 'meta': {}}), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

double _dist(Map p, num lat, num lng) {
  // Đủ dùng cho bản xem thử: quy đổi độ sang mét quanh vĩ độ 20.
  final dy = ((p['lat'] as num) - lat) * 111320, dx = ((p['lng'] as num) - lng) * 104000;
  return sqrt(dx * dx + dy * dy);
}

/// Kiểm như máy chủ thật (rút gọn) — giữ nguyên câu chữ của máy chủ để thấy ứng dụng xử lý lỗi máy chủ trả về.
List<String> _guard(Map<String, dynamic> d, String action, Map input, Map ctx) {
  final errors = <String>[];
  final photos = (input['photos'] as List?) ?? const [];
  final reason = '${input['reason'] ?? ''}'.trim();
  if (action == 'receive_handover') {
    if ('${input['handover_code'] ?? ''}' != _handoverCode) errors.add('Mã bàn giao không đúng');
    if (!photos.any((p) => (p as Map)['kind'] == 'goods')) errors.add('Bắt buộc ảnh hàng');
  }
  if (action == 'pick_up' && !photos.any((p) => (p as Map)['kind'] == 'goods')) errors.add('Bắt buộc ảnh hàng');
  if (action == 'request_handover' || action == 'request_stock_in') {
    final point = action == 'request_handover' ? _station : _warehouse;
    final label = action == 'request_handover' ? 'điểm bàn giao tại bến' : 'Sao Nghệ';
    if (reason.isEmpty) {
      if (ctx['lat'] is! num || ctx['lng'] is! num) {
        errors.add('Cần toạ độ hiện tại tại $label, hoặc ghi lý do');
      } else {
        final m = _dist(point, ctx['lat'] as num, ctx['lng'] as num);
        if (m > 500) errors.add('Vị trí cách $label ${m.round()} m (> 500 m): phải ghi lý do');
      }
    }
  }
  return errors;
}

Future<http.Response> _handle(http.Request req) async {
  final path = req.url.path;
  await Future<void>.delayed(const Duration(milliseconds: 250));
  final exp = DateTime.now().add(const Duration(hours: 8)).millisecondsSinceEpoch ~/ 1000;
  if (path.endsWith('/login')) {
    final u = '${(jsonDecode(req.body) as Map)['username']}'.trim().toLowerCase();
    return _ok({'token': 't-$u', 'refreshToken': '$u.r1', 'exp': exp});
  }
  if (path.endsWith('/refresh-token')) return _ok({'token': 't-thu', 'refreshToken': 'thu.r2', 'exp': exp});
  if (path.endsWith('/logout')) return _ok({'logged_out': true});
  if (path.endsWith('/upload')) {
    // Mạng chậm: ảnh mất 12 giây mới lên xong — để thấy "ảnh đang tải".
    await Future<void>.delayed(const Duration(seconds: 12));
    _uploads++;
    return http.Response(jsonEncode([{'url': '/attachments/xem-thu-$_uploads.jpg'}]), 200, headers: {'content-type': 'application/json'});
  }
  final args = req.body.isEmpty ? const [] : jsonDecode(req.body) as List;
  if (path.endsWith('/kv.request/me')) {
    final u = (req.headers['Authorization'] ?? '').replaceFirst('Bearer t-', '');
    return _ok({'username': u.isEmpty ? 'taixe.thu' : u, 'name': 'Tài xế xem thử', 'party_id': 1, 'is_driver': true, 'driver_types': ['xeca', '3pl']});
  }
  if (path.endsWith('/kv.device/register') || path.endsWith('/kv.device/unregister')) return _ok(true);
  if (path.endsWith('/kv.request/my_jobs')) {
    final done = args.isNotEmpty && args.first == 'done';
    return _ok([
      for (final d in _db.values)
        if (const ['closed', 'completed', 'archived', 'cancelled', 'rejected'].contains((d['request'] as Map)['status']) == done)
          {...(d['request'] as Map), 'actions': d['driver_actions'], 'my_roles': d['roles'], 'hub': d['hub']},
    ]);
  }
  if (path.endsWith('/kv.request/detail')) {
    final d = _db['${args.first}'];
    if (d == null) return _fail('NOT_FOUND');
    _demoPush('${args.first}'); // @moi
    return _ok(d);
  }
  if (path.endsWith('/kv.request/act')) {
    final id = '${args[0]}', action = '${args[1]}';
    final input = Map<String, dynamic>.from(args[2] as Map), ctx = Map<String, dynamic>.from(args[3] as Map);
    final d = _db[id];
    if (d == null) return _fail('NOT_FOUND');
    if (!(d['driver_actions'] as List).contains(action)) return _fail('INVALID_TRANSITION');
    final errors = _guard(d, action, input, ctx);
    if (errors.isNotEmpty) return _fail('VALIDATION', errors);
    final next = applyLocally(d, action, input, at: DateTime.now());
    final cps = (next['checkpoints'] as List).cast<Map>();
    cps.last
      ..['actor'] = 'taixe.thu'
      ..remove('pending')
      ..['photos'] = input['photos'] ?? const []
      ..['reason'] = input['reason'];
    (next['request'] as Map)['version'] = ((d['request'] as Map)['version'] as int) + 1;
    _db[id] = next;
    return _ok({'status': (next['request'] as Map)['status']});
  }
  return http.Response('not found', 404);
}

// @moi-dau
bool _pushed = false;

/// Mở chi tiết đơn bước 9 lần đầu: 15 giây sau có nhắc việc của ĐƠN KHÁC, 30 giây sau có nhắc của chính đơn này.
void _demoPush(String id) {
  if (id != 'd9' || _pushed) return;
  _pushed = true;
  Timer(const Duration(seconds: 15), () => PushService.instance.emitForegroundForTest(const PushTarget(
      requestId: 'd4', code: 'KV1-261223-00064', title: 'XECA · KV1-261223-00064', body: 'Cần làm: Chốt lịch nhận hàng tại bến')));
  Timer(const Duration(seconds: 30), () => PushService.instance.emitForegroundForTest(const PushTarget(
      requestId: 'd9', code: 'KV1-261223-00063', title: 'XECA · KV1-261223-00063', body: 'Tài xế XECA đã tới bến')));
}
// @moi-cuoi

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppConfig.init(env: Environment.dev);
  await AppInfo.load();
  _seed();
  ApiClient.client = MockClient(_handle);
  runApp(const ProviderScope(child: XecaDriverApp()));
}
