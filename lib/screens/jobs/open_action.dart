import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/action_spec.dart';
import '../../models/job_view.dart';
import '../../models/models.dart';
import '../../models/server_errors.dart';
import '../../providers/session_provider.dart';
import '../../services/action_runner.dart';
import '../../services/api_client.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/top_notice.dart';
import 'action_form_screen.dart';
import 'count_screen.dart';
import 'step_screens.dart';

/// Đợt B — mỗi thao tác chính mở đúng một màn việc. Nút trên thẻ đơn, nút ở chi tiết đơn và thông báo đẩy đều đi qua đây.
/// Trả true khi đơn đã đổi (màn gọi tải lại).
Future<bool> openAction(BuildContext context, WidgetRef ref, RequestDetail d, String action) async {
  if (action == 'request_handover') return sendArrived(context, ref, d);
  // Kho tổng chưa xuất / đang sửa phiếu: không mở màn đếm (chi tiết đơn đang hiện màn chờ).
  if ((action == 'pick_up' || action == 'report_pickup_diff') && waitingStock(d.job)) return false;
  final Widget screen = switch (action) {
    'accept_hn' => AcceptScreen(detail: d),
    'pick_up' || 'report_pickup_diff' => CountScreen(step: 7, detail: d),
    'receive_handover' => CountScreen(step: 9, detail: d),
    'confirm_diff_report' => DiffConfirmScreen(detail: d),
    'start_transit' || 'request_stock_in' => TransitScreen(detail: d),
    'receive_px' || 'ship' => ShipOutScreen(detail: d),
    _ => ActionFormScreen(spec: actionSpecs[action]!, detail: d),
  };
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
  return r ?? false;
}

/// Thao tác mở được bằng một màn (có trong bảng cấu hình của ứng dụng).
bool canOpen(String action) => actionSpecs.containsKey(action);

/// "Tôi đã tới bến" (bước 8): gửi thẳng từ thẻ đơn / chi tiết, không qua màn nhập. Chỉ khi máy chủ từ chối và đòi lý do
/// (gửi xa điểm bàn giao) mới mở phần lý do rồi gửi lại. Xong thì mở màn mã 6 số (bản phác 07).
Future<bool> sendArrived(BuildContext context, WidgetRef ref, RequestDetail d) async {
  final account = TokenStorage.normalize(ref.read(sessionProvider).me?.username ?? '');
  final spec = actionSpecs['request_handover']!;
  final s = initialState(spec, d);
  try {
    await ActionRunner.run(account: account, d: d, action: spec.name, title: spec.title, input: buildInput(spec, d, s));
    if (!context.mounted) return true;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => HandoverScreen(requestId: d.job.id, initial: d, sentAt: DateTime.now(), code: s.shownHandoverCode)));
    return true;
  } on ApiException catch (e) {
    if (!context.mounted) return false;
    final issues = e.details.map((m) => serverIssueFor(m, d)).toList();
    if (issues.any((i) => i.field == F.reason)) {
      final r = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => ActionFormScreen(spec: spec, detail: d, initialIssues: issues)));
      return r ?? false;
    }
    return handleRunError(context, e);
  } on Object {
    if (context.mounted) TopNotice.show(kNotSent, color: AppColors.red);
    return false;
  }
}
