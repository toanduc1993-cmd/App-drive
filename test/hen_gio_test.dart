// 1.3.0+21 — màn "Hẹn giờ nhận ở bến": ngày yêu cầu đã qua thì chọn sẵn hôm nay; giờ đã qua chỉ nhắc dòng vàng, không chặn.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/models/action_spec.dart';
import 'package:xeca_driver/models/models.dart';
import 'package:xeca_driver/screens/jobs/action_form_screen.dart';
import 'package:xeca_driver/widgets/flow_kit.dart';

RequestDetail scheduleDetail(String requestedDate) => RequestDetail.fromJson({
      'request': {'id': 'r1', 'code': 'KV1-THU-1', 'leg': 1, 'status': 'confirmed', 'version': 2, 'meta': {},
        'requested_date': requestedDate},
      'hub': {'code': 'SN', 'name': 'Sao Nghệ', 'partner': 'Sao Nghệ'},
      'lines': [
        {'id': 'l1', 'product_code': 'NRC36', 'product_name': 'Nước rửa chén 3,6kg', 'unit': 'can', 'qty': 200, 'lot': '0516B'},
      ],
      'checkpoints': [],
      'documents': [],
      'driver_actions': ['schedule'],
    });

void main() {
  setUpAll(() => AppConfig.init(env: Environment.dev));
  final now = DateTime(2026, 12, 25, 15, 30); // 15:30 ngày 25/12

  Future<void> open(WidgetTester tester, String requestedDate) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(
        home: ActionFormScreen(key: ValueKey(requestedDate), spec: actionSpecs['schedule']!, detail: scheduleDetail(requestedDate), clock: () => now))));
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String text) =>
      tester.widget<ChoicePill>(find.widgetWithText(ChoicePill, text)).selected;

  test('ngày chọn sẵn: đã qua thì hôm nay, từ hôm nay trở đi thì giữ', () {
    expect(scheduleInitialDay('2026-12-24', now), DateTime(2026, 12, 25));
    expect(scheduleInitialDay('2026-11-01', now), DateTime(2026, 12, 25));
    expect(scheduleInitialDay('2026-12-25', now), DateTime(2026, 12, 25));
    expect(scheduleInitialDay('2026-12-27', now), DateTime(2026, 12, 27));
    expect(scheduleInitialDay(null, now), isNull);
    expect(scheduleInitialDay('sai', now), isNull);
    expect(pickupTimePassed(DateTime(2026, 12, 25, 14), now), isTrue);
    expect(pickupTimePassed(DateTime(2026, 12, 25, 16), now), isFalse);
    expect(pickupTimePassed(null, now), isFalse);
  });

  testWidgets('đơn có ngày yêu cầu hôm qua: chọn sẵn "Hôm nay"; giờ đã qua hiện dòng vàng nhưng vẫn chốt được', (tester) async {
    await open(tester, '2026-12-24');
    expect(selected(tester, 'Hôm nay 25/12'), isTrue);
    expect(find.byKey(const Key('past-time-note')), findsNothing);

    await tester.tap(find.byKey(const Key('time-14')));
    await tester.pumpAndSettle();
    expect(find.text('Giờ này đã qua. Kiểm tra lại ngày và giờ.'), findsOneWidget);
    // Không chặn: nút chốt lịch vẫn bấm được và mang giờ đã chọn.
    final btn = find.widgetWithText(FilledButton, 'Chốt lịch: 14:00 hôm nay');
    expect(btn, findsOneWidget);
    expect(tester.widget<FilledButton>(btn).onPressed, isNotNull);

    // Đổi sang ngày mai thì giờ không còn là giờ đã qua: dòng vàng mất.
    await tester.tap(find.text('Ngày mai 26/12'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('past-time-note')), findsNothing);
  });

  testWidgets('đơn có ngày yêu cầu từ hôm nay trở đi: giữ ngày yêu cầu, giờ sau hiện tại không có dòng vàng', (tester) async {
    await open(tester, '2026-12-27');
    expect(find.widgetWithText(ChoicePill, 'Ngày 27/12'), findsOneWidget);
    expect(selected(tester, 'Ngày 27/12'), isTrue);
    await tester.tap(find.byKey(const Key('time-7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('past-time-note')), findsNothing);

    await open(tester, '2026-12-25');
    expect(selected(tester, 'Hôm nay 25/12'), isTrue);
    await tester.tap(find.byKey(const Key('time-10')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('past-time-note')), findsOneWidget, reason: 'hôm nay 10:00 khi đã 15:30');
  });
}
