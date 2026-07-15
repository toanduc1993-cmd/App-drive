import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:btnet_member/screens/login/login_screen.dart';

void main() {
  testWidgets('Login screen hiển thị tiêu đề & nút đăng nhập', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    expect(find.text('BTNET Member'), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.text('Số điện thoại'), findsOneWidget);
  });
}
