import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'services/app_info.dart';
import 'services/push_service.dart';
import 'services/screen_lock.dart';

/// Entrypoint build cứng môi trường LAB: `flutter run -t lib/main_dev.dart`.
/// Dùng khi muốn ép LAB không phụ thuộc lựa chọn đã lưu (tester/CI).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await lockPortraitOnPhone();
  AppConfig.init(env: Environment.dev);
  await AppInfo.load();
  await PushService.instance.init(); // thiếu FIREBASE_* thì tự tắt
  runApp(const ProviderScope(child: XecaDriverApp()));
}
