import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';
import '../services/net_monitor.dart';
import '../services/session_manager.dart';
import '../services/sync_queue.dart';
import '../theme/app_theme.dart';

/// Nối hàng đợi ngoại tuyến vào app (SPEC app §4.8): gửi lại khi app mở lại, làm mới dữ liệu sau khi đồng bộ,
/// báo thao tác bị từ chối, và băng trạng thái mạng ở cuối màn hình.
class SyncHost extends ConsumerStatefulWidget {
  const SyncHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SyncHost> createState() => _SyncHostState();
}

class _SyncHostState extends ConsumerState<SyncHost> with WidgetsBindingObserver {
  Timer? _tick;
  int _rejected = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final q = SyncQueue.instance;
    q.onSynced = (item) {
      ref.invalidate(jobsProvider);
      ref.invalidate(detailProvider(item.requestId));
    };
    q.addListener(_onQueue);
    // Mạng yếu kéo dài → ngoại tuyến (URD 8.1): đánh giá lại định kỳ.
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => NetMonitor.instance.tick());
    unawaited(q.load().then((_) => q.kick()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SyncQueue.instance.removeListener(_onQueue);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(SyncQueue.instance.kick());
  }

  void _onQueue() {
    final n = SyncQueue.instance.items.where((i) => i.state == 'rejected').length;
    if (n > _rejected) {
      ref.invalidate(jobsProvider);
      SessionManager.messengerKey.currentState?.showSnackBar(const SnackBar(
        backgroundColor: AppColors.red,
        duration: Duration(seconds: 8),
        content: Text('Có thao tác bị từ chối khi đồng bộ — xem ở "Việc của tôi" và làm lại theo trạng thái mới'),
      ));
    }
    _rejected = n;
  }

  @override
  Widget build(BuildContext context) => Column(children: [Expanded(child: widget.child), const NetBanner()]);
}

/// Băng trạng thái mạng + số thao tác chờ (URD 8.1).
class NetBanner extends StatelessWidget {
  const NetBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([NetMonitor.instance, SyncQueue.instance]),
      builder: (context, _) {
        final status = NetMonitor.instance.status;
        final n = SyncQueue.instance.pendingCount;
        final (Color? bg, String? text) = switch (status) {
          NetStatus.offline => (AppColors.red, 'Ngoại tuyến – thao tác sẽ đồng bộ khi có mạng'),
          NetStatus.weak => (AppColors.amber, 'Mạng yếu – đang đồng bộ'),
          NetStatus.online => n > 0 ? (AppColors.brand, 'Đang đồng bộ') : (null, null),
        };
        if (bg == null) return const SizedBox.shrink();
        return Material(
          color: bg,
          child: SafeArea(
            top: false,
            child: InkWell(
              onTap: () => SyncQueue.instance.kick(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  Icon(status == NetStatus.online ? Icons.sync : Icons.cloud_off, size: 18, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text!, style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: Colors.white))),
                  if (n > 0)
                    Text('$n chờ', style: AppTheme.manrope(size: 13, weight: FontWeight.w700, color: Colors.white)),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
