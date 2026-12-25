import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/splash_screen.dart';
import 'services/session_manager.dart';
import 'theme/app_theme.dart';
import 'widgets/env_badge.dart';
import 'widgets/keyboard_host.dart';
import 'widgets/push_listener.dart';
import 'widgets/sync_host.dart';
import 'widgets/top_notice.dart';
import 'widgets/upgrade_host.dart';

class XecaDriverApp extends StatelessWidget {
  const XecaDriverApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'XECA Tài xế',
      navigatorKey: SessionManager.navigatorKey,
      scaffoldMessengerKey: SessionManager.messengerKey,
      navigatorObservers: [SessionManager.routeObserver],
      theme: AppTheme.build(),
      home: const SplashScreen(),
      debugShowCheckedModeBanner: false,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Bọc mọi route: bản không phải prod luôn thấy môi trường + backend đang nối.
      builder: (context, child) => KeyboardHost(
          child: UpgradeHost(
              child: PushListener(child: TopNoticeHost(child: SyncHost(child: EnvBadge(child: child ?? const SizedBox.shrink())))))),
    );
  }
}
