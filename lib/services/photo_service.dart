import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

/// Máy ảnh không mở được (1.3.0+22). [denied]: tài xế đã từ chối quyền dùng máy ảnh; còn lại là lỗi khác của máy.
class CameraProblem implements Exception {
  final bool denied;
  const CameraProblem({required this.denied});
}

/// Chụp ảnh bằng chứng bằng CAMERA (không lấy thư viện — ảnh phải chụp tại chỗ).
/// Nén cạnh dài ≤1.600 px, chất lượng 80 (YCBS-01 §12.4) để tải nhanh trên mạng yếu; server nén lại lần nữa.
class PhotoService {
  static final ImagePicker _picker = ImagePicker();

  /// Tối đa 10 ảnh mỗi thao tác (máy chủ cũng chặn).
  static const maxPerAction = 10;

  /// Kiểm thử giao diện: thay camera thật.
  @visibleForTesting
  static Future<File?> Function()? captureOverride;

  /// Kiểm thử giao diện: thay việc mở phần cài đặt của ứng dụng.
  @visibleForTesting
  static Future<void> Function()? openSettingsOverride;

  /// Trả null khi tài xế tự bấm huỷ. Không mở được máy ảnh thì ném [CameraProblem].
  static Future<File?> capture() async {
    try {
      if (captureOverride != null) return await captureOverride!();
      final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
      return x == null ? null : File(x.path);
    } on PlatformException catch (e) {
      throw CameraProblem(denied: e.code.contains('access_denied') || e.code.contains('access_restricted'));
    } on CameraProblem {
      rethrow;
    } catch (_) {
      throw const CameraProblem(denied: false);
    }
  }

  /// Nút "Mở cài đặt": phần quyền của ứng dụng trong cài đặt điện thoại.
  static Future<void> openSettings() async {
    if (openSettingsOverride != null) return openSettingsOverride!();
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }
}
