import 'package:intl/intl.dart';

final _num = NumberFormat.decimalPattern('vi_VN');
final _dt = DateFormat('HH:mm dd/MM/yyyy');
final _d = DateFormat('dd/MM/yyyy');

/// 1234.5 → "1.234,5"
String formatQty(num? v) => v == null ? '—' : _num.format(v);

/// ISO/DateTime → "08:30 29/09/2026" (giờ máy).
String formatDateTime(dynamic v) {
  final d = v is DateTime ? v : DateTime.tryParse('${v ?? ''}');
  return d == null ? '—' : _dt.format(d.toLocal());
}

/// "2026-09-29" → "29/09/2026"
String formatDate(dynamic v) {
  final d = v is DateTime ? v : DateTime.tryParse('${v ?? ''}');
  return d == null ? '—' : _d.format(d);
}
