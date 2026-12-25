import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Vì sao chưa lấy được vị trí (1.3.0+22): tắt Định vị và bị từ chối quyền là hai việc khác nhau với tài xế.
enum LocFail { serviceOff, denied, deniedForever, timeout }

/// Kết quả một lần lấy vị trí: có vị trí, hoặc lý do không có.
class LocateResult {
  final ({double lat, double lng})? pos;
  final LocFail? fail;
  const LocateResult(this.pos, [this.fail]);
}

/// Vị trí hiện tại cho `ctx.lat/lng` (geofence b8/b11, bắt buộc ở b18). Trả null nếu tắt GPS,
/// bị từ chối quyền hoặc quá thời gian — form tự quyết có cho gửi tiếp hay không.
class LocationService {
  /// Kiểm thử giao diện: thay định vị thật.
  @visibleForTesting
  static Future<({double lat, double lng})?> Function()? currentOverride;

  /// Kiểm thử giao diện: thay định vị thật, kèm lý do khi không có vị trí.
  @visibleForTesting
  static Future<LocateResult> Function()? locateOverride;

  /// Kiểm thử giao diện: thay việc mở phần cài đặt của điện thoại.
  @visibleForTesting
  static Future<void> Function(LocFail fail)? openSettingsOverride;

  /// Kiểm thử giao diện: lần gọi [locate] gần nhất có được hỏi quyền hay không.
  @visibleForTesting
  static bool? lastAsk;

  static Future<({double lat, double lng})?> current() async => (await locate()).pos;

  /// [ask] = false: chỉ kiểm lại, không hiện hộp hỏi quyền (dùng khi quay lại màn — hộp hỏi quyền đóng
  /// cũng làm ứng dụng "quay lại", hỏi tiếp ở đó thì tài xế bị hỏi hai lần liền và Android coi là từ chối hẳn).
  static Future<LocateResult> locate({bool ask = true}) async {
    lastAsk = ask;
    if (locateOverride != null) return locateOverride!();
    if (currentOverride != null) {
      final p = await currentOverride!();
      return LocateResult(p, p == null ? LocFail.timeout : null);
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return const LocateResult(null, LocFail.serviceOff);
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && ask) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) return const LocateResult(null, LocFail.denied);
      if (perm == LocationPermission.deniedForever) return const LocateResult(null, LocFail.deniedForever);
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return LocateResult((lat: p.latitude, lng: p.longitude));
    } catch (_) {
      return const LocateResult(null, LocFail.timeout);
    }
  }

  /// Nút "Mở cài đặt định vị": Định vị tắt → phần Vị trí của điện thoại; bị từ chối quyền → phần quyền của ứng dụng.
  static Future<void> openSettings(LocFail fail) async {
    if (openSettingsOverride != null) return openSettingsOverride!(fail);
    try {
      if (fail == LocFail.serviceOff) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }
}
