import 'package:flutter_test/flutter_test.dart';

import 'package:xeca_driver/services/push_service.dart';
import 'package:xeca_driver/services/token_storage.dart';

void main() {
  const accounts = [
    SavedAccount(username: 'taixe.xeca', name: 'X', driverTypes: ['xeca'], hasSession: true),
    SavedAccount(username: 'taixe.sn01', name: 'S', driverTypes: ['3pl'], hasSession: true),
    SavedAccount(username: 'taixe.sn02', name: 'S2', driverTypes: ['3pl'], hasSession: false),
  ];
  PushTarget target(String? username) => PushTarget(requestId: 'r1', username: username);

  group('Push — đọc data thông báo', () {
    test('should parse a kv_request notification and normalize username', () {
      final t = parsePushData({'type': 'kv_request', 'request_id': 'r1', 'code': 'KV1-1', 'username': ' TaiXe.SN01 '});
      expect(t!.requestId, 'r1');
      expect(t.code, 'KV1-1');
      expect(t.username, 'taixe.sn01');
    });

    test('should ignore other notification types or missing request id', () {
      expect(parsePushData({'type': 'other', 'request_id': 'r1'}), isNull);
      expect(parsePushData({'type': 'kv_request'}), isNull);
    });
  });

  group('Push — app đang mở', () {
    // Hồi quy: thông báo thử (type 'test') tới khi app mở bị bỏ qua — Android không tự hiện, app không hiện gì.
    test('should show any titled notification while the app is open', () {
      final t = foregroundTarget({'type': 'test'}, 'XECA · Thử thông báo', 'Thông báo thử');
      expect(t, isNotNull);
      expect(t!.hasRequest, isFalse);
      expect(t.title, 'XECA · Thử thông báo');
    });

    test('should keep request data for job notifications and skip empty ones', () {
      expect(foregroundTarget({'type': 'kv_request', 'request_id': 'r1'}, 'XECA', 'Cần làm')!.hasRequest, isTrue);
      expect(foregroundTarget({}, null, null), isNull);
    });
  });

  group('Push — bấm thông báo', () {
    test('should open directly for the active account (or when no username)', () {
      expect(routeFor(target('taixe.xeca'), 'taixe.xeca', accounts), PushRoute.open);
      expect(routeFor(target(null), 'taixe.xeca', accounts), PushRoute.open);
    });

    test('should switch to another saved account that still has a session', () {
      expect(routeFor(target('taixe.sn01'), 'taixe.xeca', accounts), PushRoute.switchAccount);
    });

    test('should ask to log in again for a saved account without session', () {
      expect(routeFor(target('taixe.sn02'), 'taixe.xeca', accounts), PushRoute.login);
    });

    test('should NOT open another user\'s job when that account is not on this device', () {
      expect(routeFor(target('nguoi.khac'), 'taixe.xeca', accounts), PushRoute.ignore);
    });
  });

  test('Push is disabled without FIREBASE_* dart-defines', () {
    expect(PushService.configured, isFalse);
  });
}
