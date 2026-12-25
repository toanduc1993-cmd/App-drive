import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'services/app_info.dart';
import 'services/push_service.dart';
import 'services/screen_lock.dart';

/// Khởi động chung cho các entry theo môi trường (main_dev/main_staging/main_prod).
/// Ép cứng `env` — mỗi entry cố định 1 môi trường lúc build (chọn có chủ đích), không phụ
/// thuộc release/debug. Muốn đổi runtime (bộ chọn trong app) thì dùng main.dart mặc định.
Future<void> bootstrap(Environment env) async {
  WidgetsFlutterBinding.ensureInitialized();
  await lockPortraitOnPhone();
  AppConfig.init(env: env);
  await AppInfo.load(); // nạp version/build để UI hiển thị đúng
  await PushService.instance.init(); // thiếu FIREBASE_* thì tự tắt
  runApp(const ProviderScope(child: XecaDriverApp()));
}
