import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:btnet_member/config/app_config.dart';
import 'package:btnet_member/widgets/env_badge.dart';

/// BUG UI: badge môi trường là OVERLAY (Stack + Positioned bottom) nên đè lên mọi thứ
/// nằm sát đáy — nhãn bottom nav, tổng thanh toán ở màn xác nhận đơn.
/// Sửa: dải CHIẾM CHỖ ở đáy (Column) → app co lại, không còn gì bị che.

const _screen = Size(393, 786); // Pixel 3 logical

/// Nội dung app giả: chiếm hết chỗ được cấp, có 1 mốc ở SÁT ĐÁY như bottom nav.
Widget _app() => Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: const Color(0xFFFFFFFF),
        child: const Align(alignment: Alignment.bottomCenter, child: SizedBox(key: Key('day-app'), height: 20, width: 100)),
      ),
    );

Future<void> _pump(WidgetTester tester, {double bottomInset = 0}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: _screen, padding: EdgeInsets.only(bottom: bottomInset)),
    child: EnvBadge(child: _app()),
  ));
}

void main() {
  group('EnvBadge · bản KHÔNG phải production', () {
    setUp(() => AppConfig.init(env: Environment.dev));

    testWidgets('hiện nhãn môi trường + host backend', (tester) async {
      await _pump(tester);
      expect(find.textContaining('LAB'), findsOneWidget);
      expect(find.textContaining('lilog1.lab.liberico.com.vn'), findsOneWidget);
    });

    testWidgets('🔺 KHÔNG đè lên app: đáy app nằm TRÊN dải badge, không giao nhau', (tester) async {
      await _pump(tester);
      final appBottom = tester.getRect(find.byKey(const Key('day-app'))).bottom;
      final stripTop = tester.getRect(find.textContaining('LAB')).top;
      expect(appBottom, lessThanOrEqualTo(stripTop),
          reason: 'đáy nội dung app phải nằm trên dải badge — chồng lên là che chữ');
    });

    testWidgets('app co lại đúng bằng chiều cao dải, dải mỏng (< 24px)', (tester) async {
      await _pump(tester);
      final appHeight = tester.getSize(find.byKey(const Key('day-app'))).height +
          tester.getRect(find.byKey(const Key('day-app'))).top;
      final stripHeight = _screen.height - appHeight;
      expect(stripHeight, greaterThan(0));
      expect(stripHeight, lessThan(24), reason: 'dải dày làm layout dev lệch prod nhiều');
    });

    testWidgets('máy có gesture bar: dải nuốt safe-area, app KHÔNG mất thêm chiều cao', (tester) async {
      await _pump(tester, bottomInset: 24);
      final appBottom = tester.getRect(find.byKey(const Key('day-app'))).bottom;
      final stripTop = tester.getRect(find.textContaining('LAB')).top;
      expect(appBottom, lessThanOrEqualTo(stripTop));
      // Dải = chữ + padding + inset 24 → app chỉ mất phần chữ, không mất thêm 24 lần nữa.
      expect(_screen.height - appBottom, greaterThan(24));
    });
  });

  group('EnvBadge · production', () {
    setUp(() => AppConfig.init(env: Environment.prod));

    testWidgets('không bọc gì, không hiện nhãn — app dùng trọn màn hình', (tester) async {
      await _pump(tester);
      expect(find.textContaining('PROD'), findsNothing);
      expect(find.byType(Column), findsNothing);
      expect(tester.getRect(find.byKey(const Key('day-app'))).bottom, _screen.height);
    });
  });
}
