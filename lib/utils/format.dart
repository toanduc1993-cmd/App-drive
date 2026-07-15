import 'package:intl/intl.dart';

final _vnd = NumberFormat.decimalPattern('vi_VN');

/// Định dạng tiền VND: 123456 → "123.456 ₫".
String formatVnd(num? amount) => '${_vnd.format(amount ?? 0)} ₫';
