import 'dart:io';

import 'package:image_picker/image_picker.dart';

/// Chụp ảnh bằng chứng bằng CAMERA (không lấy thư viện — ảnh phải chụp tại chỗ).
/// Nén sẵn ≤1920px, chất lượng 80 để tải nhanh trên mạng yếu; server nén lại lần nữa.
class PhotoService {
  static final ImagePicker _picker = ImagePicker();

  static Future<File?> capture() async {
    final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1920, maxHeight: 1920, imageQuality: 80);
    return x == null ? null : File(x.path);
  }
}
