import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/app_config.dart';

/// Khởi động chung cho các entry theo môi trường (main_dev/main_staging/main_prod).
/// Ép cứng `env` — mỗi entry cố định 1 môi trường lúc build (chọn có chủ đích), không phụ
/// thuộc release/debug. Muốn đổi runtime (bộ chọn trong app) thì dùng main.dart mặc định.
Future<void> bootstrap(Environment env) async {
  WidgetsFlutterBinding.ensureInitialized();
  AppConfig.init(env: env);
  runApp(const ProviderScope(child: BtnetMemberApp()));
}
