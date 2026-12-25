import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/screens/jobs/jobs_screen.dart';
import 'package:xeca_driver/screens/login/login_screen.dart';

void main() {
  setUpAll(() => AppConfig.init(env: Environment.dev));

  testWidgets('Màn đăng nhập hiển thị tên app, ô tên đăng nhập và nút đăng nhập', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: LoginScreen())));
    expect(find.text('XECA Tài xế'), findsOneWidget);
    expect(find.text('Tên đăng nhập'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Đăng nhập'), findsOneWidget);
  });

  // Đợt B (bản phác 10): nhãn loại chuyến, mã đơn nhấn 5 số cuối, nút vào thẳng việc cần làm, "Xem đơn".
  testWidgets('Thẻ đơn: nhãn loại chuyến, 5 số cuối mã đơn, nút vào thẳng việc cần làm', (tester) async {
    final job = Job.fromJson({
      'id': 'r1', 'code': 'KV1-260929-00007', 'leg': 1, 'status': 'confirmed', 'status_text': 'Đối tác đã xác nhận',
      'pickup': {'name': 'Kho tổng BTCOM'}, 'drop_point': {'name': 'Kho Văn Minh'}, 'requested_date': '2026-09-30',
      'hub': {'code': 'VM_HUB', 'name': 'Kho Văn Minh', 'partner': 'Văn Minh'},
      'actions': ['schedule'], 'my_roles': ['drv_sn'], 'total_weight': 420,
    });
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: JobCard(job: job))))));
    expect(find.text('Về kho Văn Minh'), findsOneWidget);
    expect(find.textContaining('00007', findRichText: true), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Hẹn giờ nhận ở bến'), findsOneWidget);
    expect(find.text('Xem đơn'), findsOneWidget);
    expect(find.textContaining('Cần làm'), findsNothing);
  });

  testWidgets('Thẻ đơn không có nút khi không còn việc cho tài xế', (tester) async {
    final job = Job.fromJson({'id': 'r2', 'code': 'KV2-1', 'leg': 2, 'status': 'completed', 'status_text': 'Hoàn tất',
      'pickup': {'name': 'Kho SN'}, 'drop_point': {'name': 'BĐ Nghi Lộc'}, 'actions': []});
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: JobCard(job: job))))));
    expect(find.byKey(const Key('card-action-r2')), findsNothing);
    expect(find.text('Bạn đã xong phần việc'), findsOneWidget);
  });
}
