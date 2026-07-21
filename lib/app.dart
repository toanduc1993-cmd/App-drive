import 'package:flutter/material.dart';

import 'screens/splash_screen.dart';
import 'services/session_manager.dart';
import 'theme/app_theme.dart';
import 'widgets/env_badge.dart';

class BtnetMemberApp extends StatelessWidget {
  const BtnetMemberApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BTNET Member',
      navigatorKey: SessionManager.navigatorKey,
      scaffoldMessengerKey: SessionManager.messengerKey,
      theme: AppTheme.build(),
      home: const SplashScreen(),
      debugShowCheckedModeBanner: false,
      // Bọc mọi route: bản không phải prod luôn thấy môi trường + backend đang nối.
      builder: (context, child) => EnvBadge(child: child ?? const SizedBox.shrink()),
    );
  }
}
