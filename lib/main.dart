import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'services/app_info.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.initFromStartup();
  await AppInfo.load();
  runApp(const ProviderScope(child: BtnetMemberApp()));
}
