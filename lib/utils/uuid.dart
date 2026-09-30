import 'dart:math';

final _rng = Random.secure();

/// UUID v4 — dùng làm `op_id` (idempotency) cho mỗi lần thao tác: bấm gửi 2 lần / mạng chập chờn
/// gửi lại thì server nhận ra trùng, không ghi mốc 2 lần.
String uuidV4() {
  final b = List<int>.generate(16, (_) => _rng.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
