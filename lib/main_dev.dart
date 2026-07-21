import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'services/app_info.dart';

/// Entrypoint build cứng môi trường LAB: `flutter run -t lib/main_dev.dart`.
/// Dùng khi muốn ép LAB không phụ thuộc lựa chọn đã lưu (tester/CI).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppConfig.init(env: Environment.dev);
  await AppInfo.load();
  runApp(const ProviderScope(child: BtnetMemberApp()));
}
