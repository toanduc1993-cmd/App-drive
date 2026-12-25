import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'services/app_info.dart';
import 'services/push_service.dart';
import 'services/screen_lock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await lockPortraitOnPhone();
  await AppConfig.initFromStartup();
  await AppInfo.load();
  await PushService.instance.init(); // thiếu FIREBASE_* thì tự tắt
  runApp(const ProviderScope(child: XecaDriverApp()));
}
