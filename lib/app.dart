import 'package:flutter/material.dart';

import 'screens/splash_screen.dart';
import 'services/session_manager.dart';
import 'theme/app_theme.dart';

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
    );
  }
}
