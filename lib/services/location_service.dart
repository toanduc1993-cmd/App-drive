import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Vị trí hiện tại cho `ctx.lat/lng` (geofence b8/b11, bắt buộc ở b18). Trả null nếu tắt GPS,
/// bị từ chối quyền hoặc quá thời gian — form tự quyết có cho gửi tiếp hay không.
class LocationService {
  /// Kiểm thử giao diện: thay định vị thật.
  @visibleForTesting
  static Future<({double lat, double lng})?> Function()? currentOverride;

  static Future<({double lat, double lng})?> current() async {
    if (currentOverride != null) return currentOverride!();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return (lat: p.latitude, lng: p.longitude);
    } catch (_) {
      return null;
    }
  }
}
