import 'package:flutter/foundation.dart';

import 'app_info.dart';

/// Buộc cập nhật (YCBS-01 §12.3): máy chủ đặt `xeca-khovan.app.min_version`; app thấp hơn thì hiện màn hình buộc cập nhật,
/// không dùng tiếp được. Hai nguồn: `kv.request.me` trả `min_app_version`, hoặc thao tác bị từ chối `UPGRADE_REQUIRED`
/// (thao tác đó vẫn nằm trong hàng đợi, gửi lại sau khi cập nhật — không mất dữ liệu).
class UpgradeGate {
  UpgradeGate._();

  /// Bản tối thiểu khi app đang thấp hơn; null = dùng bình thường.
  static final ValueNotifier<String?> required = ValueNotifier<String?>(null);

  /// [min] từ máy chủ (null / rỗng = không yêu cầu).
  static void check(String? min) {
    if (min == null || min.trim().isEmpty) return;
    if (AppInfo.version.isEmpty || versionLess(AppInfo.version, min.trim())) required.value = min.trim();
  }

  /// Máy chủ từ chối vì app cũ; [message] có dạng "… bản 1.2.0 trở lên".
  static void rejected(String message) {
    final m = RegExp(r'(\d+(?:\.\d+)+)').firstMatch(message);
    required.value = m?.group(1) ?? required.value ?? '?';
  }

  @visibleForTesting
  static void reset() => required.value = null;
}

/// a < b theo từng phần số ("1.10.0" > "1.9.3"); phần thiếu coi là 0.
bool versionLess(String a, String b) {
  List<int> parts(String v) => v.split(RegExp(r'[.+-]')).map((x) => int.tryParse(x) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p < q;
  }
  return false;
}
