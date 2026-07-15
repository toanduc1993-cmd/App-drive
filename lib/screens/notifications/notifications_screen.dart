import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// §4.8 — Hộp thư thông báo trong app + đánh dấu đã đọc.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(memberApiProvider).inbox();
  }

  Future<void> _refresh() async {
    final f = ref.read(memberApiProvider).inbox();
    setState(() => _future = f);
    await f;
  }

  String _s(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && v.toString().isNotEmpty) return v.toString();
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          const SubHeader(title: 'Thông báo'),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return ErrorView(message: '${snap.error}', onRetry: _refresh);
                  final items = snap.data ?? const [];
                  if (items.isEmpty) {
                    return ListView(children: [
                      const SizedBox(height: 120),
                      Icon(Icons.notifications_none_rounded, size: 64, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      Center(child: Text('Chưa có thông báo', style: AppTheme.manrope(color: AppColors.muted))),
                    ]);
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _tile(items[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> m) {
    final read = m['read'] == true || m['is_read'] == true;
    final title = _s(m, ['title', 'subject', 'name', 'header']);
    final body = _s(m, ['body', 'message', 'content', 'description']);
    final time = _s(m, ['created_at', 'time', 'date']);
    return AppCard(
      onTap: () async {
        final id = m['id'];
        if (id != null && !read) {
          await ref.read(memberApiProvider).markRead(id as int);
          _refresh();
        }
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconTile(icon: Icons.notifications_rounded, color: AppColors.brand, bg: AppColors.tintBlue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title.isEmpty ? 'Thông báo' : title, style: AppTheme.manrope(size: 15, weight: read ? FontWeight.w600 : FontWeight.w800)),
                if (body.isNotEmpty) ...[const SizedBox(height: 3), Text(body, style: AppTheme.manrope(size: 14, color: AppColors.secondary, height: 1.35))],
                if (time.isNotEmpty) ...[const SizedBox(height: 6), Text(_fmt(time), style: AppTheme.manrope(size: 12, color: AppColors.muted))],
              ],
            ),
          ),
          if (!read) Container(width: 9, height: 9, margin: const EdgeInsets.only(top: 4), decoration: const BoxDecoration(color: AppColors.amber, shape: BoxShape.circle)),
        ],
      ),
    );
  }

  String _fmt(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return iso;
    }
  }
}
