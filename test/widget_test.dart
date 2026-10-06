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

  testWidgets('Thẻ việc hiện mã, chặng, trạng thái và nút việc cần làm', (tester) async {
    final job = Job.fromJson({
      'id': 'r1', 'code': 'KV1-260929-00007', 'leg': 1, 'status': 'confirmed', 'status_text': 'Đối tác đã xác nhận',
      'pickup': {'name': 'Kho tổng BTCOM'}, 'drop_point': {'name': 'Kho Văn Minh'}, 'requested_date': '2026-09-30',
      'hub': {'code': 'VM_HUB', 'name': 'Kho Văn Minh', 'partner': 'Văn Minh'},
      'actions': ['schedule'], 'my_roles': ['drv_sn'],
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: JobCard(job: job))));
    expect(find.text('KV1-260929-00007'), findsOneWidget);
    expect(find.textContaining('Kho tổng → Văn Minh'), findsOneWidget, reason: 'nhãn chặng theo tên đối tác (ADR XK-0006)');
    expect(find.text('Đối tác đã xác nhận'), findsOneWidget);
    expect(find.text('Cần làm: Chốt lịch nhận hàng tại bến'), findsOneWidget);
  });

  testWidgets('Thẻ việc không có nút khi không còn việc cho tài xế', (tester) async {
    final job = Job.fromJson({'id': 'r2', 'code': 'KV2-1', 'leg': 2, 'status': 'completed', 'status_text': 'Hoàn tất',
      'pickup': {'name': 'Kho SN'}, 'drop_point': {'name': 'BĐ Nghi Lộc'}, 'actions': []});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: JobCard(job: job))));
    expect(find.textContaining('Cần làm'), findsNothing);
  });
}
