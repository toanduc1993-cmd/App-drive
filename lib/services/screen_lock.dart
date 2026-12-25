import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Màn hình của tài xế (1.3.0+22): điện thoại chỉ dùng màn dọc (xoay ngang thì nút chính bị đẩy khuất); máy tính bảng giữ như cũ.
/// Chưa biết cỡ màn (lúc khởi động sớm) thì coi là điện thoại.
Future<void> lockPortraitOnPhone() async {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  final v = views.isEmpty ? null : views.first;
  final shortest = v == null || v.devicePixelRatio == 0 ? 0.0 : v.physicalSize.shortestSide / v.devicePixelRatio;
  if (shortest >= 600) return;
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
}

/// Chữ hệ thống phóng to tối đa 1,3 lần (1.3.0+22): chữ to hơn nữa thì tràn khung, nút chính bị đẩy khuất.
const kMaxTextScale = 1.3;
