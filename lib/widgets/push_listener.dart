import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';
import '../providers/session_provider.dart';
import '../screens/jobs/job_detail_screen.dart';
import '../screens/login/login_screen.dart';
import '../services/push_service.dart';
import '../services/session_manager.dart';
import '../services/token_storage.dart';
import 'account_switcher.dart';

/// Nối thông báo đẩy vào app (SPEC app §4.7):
/// - đăng ký token cho mọi tài khoản đã lưu mỗi khi danh sách tài khoản đổi;
/// - app đang mở: thanh báo "Xem" + làm mới "Việc của tôi";
/// - bấm thông báo: mở chi tiết, chuyển tài khoản nếu thông báo dành cho tài khoản khác đã lưu (§4.6).
class PushListener extends ConsumerStatefulWidget {
  const PushListener({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<PushListener> createState() => _PushListenerState();
}

class _PushListenerState extends ConsumerState<PushListener> {
  final _subs = <StreamSubscription<PushTarget>>[];

  @override
  void initState() {
    super.initState();
    final push = PushService.instance;
    _subs.add(push.foreground.listen(_onForeground));
    _subs.add(push.opened.listen(_open));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _onForeground(PushTarget t) {
    if (t.hasRequest) ref.invalidate(jobsProvider);
    SessionManager.messengerKey.currentState?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text([t.title ?? t.code ?? 'XECA', if (t.body != null) t.body].join(' — ')),
      action: t.hasRequest ? SnackBarAction(label: 'Xem', onPressed: () => _open(t)) : null,
    ));
  }

  Future<void> _open(PushTarget t) async {
    if (!t.hasRequest) return;
    final nav = SessionManager.navigatorKey.currentState;
    final ctx = SessionManager.navigatorKey.currentContext;
    if (nav == null || ctx == null) return;
    final session = ref.read(sessionProvider);
    final active = session.me == null ? null : TokenStorage.normalize(session.me!.username);
    switch (routeFor(t, active, session.accounts)) {
      case PushRoute.open:
        if (session.status != SessionStatus.authenticated) return;
        await nav.push(MaterialPageRoute(builder: (_) => JobDetailScreen(requestId: t.requestId)));
      case PushRoute.switchAccount:
        await switchAccountAndGo(ctx, ref, t.username!, openRequestId: t.requestId);
      case PushRoute.login:
        await nav.push(MaterialPageRoute(builder: (_) => LoginScreen(initialUsername: t.username, addAccount: true)));
      case PushRoute.ignore:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SessionState>(sessionProvider, (prev, next) {
      if (next.status != SessionStatus.authenticated) return;
      unawaited(PushService.instance.syncAccounts(next.accounts));
      // Thông báo đã mở app từ trạng thái tắt: xử lý khi đã vào phiên.
      final initial = PushService.instance.initialTarget;
      if (initial != null) {
        PushService.instance.initialTarget = null;
        WidgetsBinding.instance.addPostFrameCallback((_) => _open(initial));
      }
    });
    return widget.child;
  }
}
