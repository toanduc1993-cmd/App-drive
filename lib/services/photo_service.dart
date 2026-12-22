import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// Chụp ảnh bằng chứng bằng CAMERA (không lấy thư viện — ảnh phải chụp tại chỗ).
/// Nén cạnh dài ≤1.600 px, chất lượng 80 (YCBS-01 §12.4) để tải nhanh trên mạng yếu; server nén lại lần nữa.
class PhotoService {
  static final ImagePicker _picker = ImagePicker();

  /// Tối đa 10 ảnh mỗi thao tác (máy chủ cũng chặn).
  static const maxPerAction = 10;

  /// Kiểm thử giao diện: thay camera thật.
  @visibleForTesting
  static Future<File?> Function()? captureOverride;

  static Future<File?> capture() async {
    if (captureOverride != null) return captureOverride!();
    final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
    return x == null ? null : File(x.path);
  }
}
