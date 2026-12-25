import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/job_view.dart';
import '../../models/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/flow_kit.dart';

/// Màn "Xong" sau mỗi thao tác thành công (bản phác 3-chung-18-Done): đã xong gì, việc tiếp theo là gì, nút đi tiếp.
class DoneScreen extends StatelessWidget {
  const DoneScreen({super.key, required this.action, required this.detail, this.queued = false, this.photosInBackground = false});
  final String action;
  final RequestDetail detail;

  /// Mất mạng: đã lưu trên máy, tự gửi khi có mạng.
  final bool queued;
  final bool photosInBackground;

  @override
  Widget build(BuildContext context) {
    final j = detail.job;
    final info = doneInfo(action, j);
    final tail = splitCode(j.code).tail;
    final weight = j.totalWeight == null ? null : '${NumberFormat.decimalPattern('vi_VN').format(j.totalWeight)} kg';
    final go = switch (info.go) {
      'directions_station' => ('Chỉ đường tới bến', () => openDirections(stationName(j), null)),
      'directions_drop' => ('Chỉ đường về kho', () => openDirections(j.drop.name, j.drop.address)),
      'directions_post' => ('Chỉ đường tới bưu điện', () => openDirections(j.drop.name, j.drop.address)),
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      // Phần trên cuộn được (điện thoại thấp, chữ to), nút luôn nằm ở đáy.
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          children: [
            const Icon(Icons.check_circle_outline, size: 112, color: AppColors.green),
            const SizedBox(height: 16),
            Text(info.title, key: const Key('done-title'), textAlign: TextAlign.center, style: AppTheme.sora(size: 26)),
            const SizedBox(height: 8),
            Text(
              key: const Key('done-sub'),
              ['Đơn $tail', if (j.leg == 2) dropName(j), if (weight != null) weight, 'lúc ${DateFormat('HH:mm').format(DateTime.now())}'].join(' · '),
              textAlign: TextAlign.center,
              style: AppTheme.manrope(size: 16, color: AppColors.inkSoft),
            ),
            const SizedBox(height: 20),
            FlowCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Việc tiếp theo của bạn',
                    style: AppTheme.manrope(size: 15, weight: FontWeight.w700, color: AppColors.secondary),
                  ),
                  const SizedBox(height: 4),
                  Text(info.nextTitle, key: const Key('done-next'), style: AppTheme.sora(size: 20)),
                  if (info.nextSub != null) ...[
                    const SizedBox(height: 4),
                    Text(info.nextSub!, style: AppTheme.manrope(size: 16, color: AppColors.inkSoft)),
                  ],
                ],
              ),
            ),
            if (queued) ...[
              const SizedBox(height: 14),
              Text(
                photosInBackground ? 'Đang gửi ảnh ở nền, ứng dụng tự gửi xong.' : 'Đã lưu trên máy, sẽ tự gửi khi có mạng.',
                key: const Key('done-queued'),
                textAlign: TextAlign.center,
                style: AppTheme.manrope(size: 16, weight: FontWeight.w700, color: const Color(0xFF8A5A00)),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (go != null) ...[
                FilledButton(
                  key: const Key('btn-done-go'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(kMainButtonHeight)),
                  onPressed: go.$2,
                  child: Text(go.$1),
                ),
                const SizedBox(height: 10),
              ],
              if (go == null)
                FilledButton(
                  key: const Key('btn-done-list'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(kMainButtonHeight)),
                  onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                  child: const Text('Về danh sách việc'),
                )
              else
                OutlinedButton(
                  key: const Key('btn-done-list'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(kMainButtonHeight)),
                  onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                  child: const Text('Về danh sách việc'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
