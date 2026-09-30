import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xeca_driver/config/app_config.dart';
import 'package:xeca_driver/providers/session_provider.dart';
import 'package:xeca_driver/services/api_client.dart';
import 'package:xeca_driver/services/token_storage.dart';

/// Máy chủ giả: token dạng `t-<username>-<n>`, refresh token `<username>.r<n>`.
class FakeServer {
  final logouts = <String>[];
  final Map<String, List<String>> types = {'taixe.xeca': ['xeca'], 'taixe.sn01': ['3pl']};
  int refreshStatus = 200;
  Completer<void>? holdMe;
  int _n = 0;

  Map<String, dynamic> _tokens(String u) {
    _n++;
    final exp = DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch ~/ 1000;
    return {'token': 't-$u-$_n', 'refreshToken': '$u.r$_n', 'exp': exp};
  }

  http.Response _ok(Object data) => http.Response(jsonEncode({'data': data, 'error': null, 'meta': {}}), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});

  Future<http.Response> handle(http.Request req) async {
    final path = req.url.path;
    if (path.endsWith('/login')) {
      final u = '${jsonDecode(req.body)['username']}'.trim().toLowerCase();
      return _ok(_tokens(u));
    }
    if (path.endsWith('/refresh-token')) {
      final rt = '${jsonDecode(req.body)['refreshToken']}';
      final u = rt.substring(0, rt.lastIndexOf('.'));
      if (refreshStatus != 200) {
        return http.Response(jsonEncode({'data': null, 'error': {'code': 'UNAUTHENTICATED', 'message': 'x'}}), refreshStatus);
      }
      return _ok(_tokens(u));
    }
    if (path.endsWith('/logout')) {
      logouts.add('${jsonDecode(req.body)['refreshToken']}');
      return _ok({'logged_out': true});
    }
    if (path.endsWith('/kv.request/me')) {
      if (holdMe != null) await holdMe!.future;
      final u = (req.headers['Authorization'] ?? '').replaceFirst('Bearer t-', '').replaceFirst(RegExp(r'-\d+$'), '');
      return _ok({'username': u, 'name': u.toUpperCase(), 'is_driver': true, 'driver_types': types[u] ?? []});
    }
    return http.Response('not found', 404);
  }
}

int _future() => DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch ~/ 1000;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;
  late ProviderContainer container;
  SessionController session() => container.read(sessionProvider.notifier);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({}); // gỡ tài khoản dọn cả hàng đợi + dữ liệu đã lưu (SPEC §4.8)
    AppConfig.init(env: Environment.dev);
    server = FakeServer();
    ApiClient.client = MockClient(server.handle);
    container = ProviderContainer();
  });
  tearDown(() => container.dispose());

  group('Nhiều tài khoản — lưu và chuyển', () {
    test('should keep both accounts and switch active account when logging in twice', () async {
      await session().login('taixe.xeca', 'pw');
      await session().login('TaiXe.SN01 ', 'pw');

      final s = container.read(sessionProvider);
      expect(s.accounts.map((a) => a.username), ['taixe.xeca', 'taixe.sn01']);
      expect(s.me!.username, 'taixe.sn01');
      expect(await TokenStorage.activeUsername(), 'taixe.sn01');
      expect(container.read(activeAccountProvider), 'taixe.sn01');

      expect(await session().switchTo('taixe.xeca'), isTrue);
      expect(container.read(sessionProvider).me!.driverTypes, ['xeca']);
      expect(container.read(sessionProvider).others.map((a) => a.username), ['taixe.sn01']);
    });

    test('should NOT store any password', () async {
      await session().login('taixe.xeca', 'mat-khau-bi-mat');
      final raw = await const FlutterSecureStorage().readAll();
      expect(raw.values.any((v) => v.contains('mat-khau-bi-mat')), isFalse);
    });

    test('should ask to log in again when switching to an account without session', () async {
      await session().login('taixe.xeca', 'pw');
      await session().login('taixe.sn01', 'pw');
      await TokenStorage.clearTokens('taixe.xeca');

      expect(await session().switchTo('taixe.xeca'), isFalse);
      expect(container.read(sessionProvider).me!.username, 'taixe.sn01');
      final saved = container.read(sessionProvider).accounts.firstWhere((a) => a.username == 'taixe.xeca');
      expect(saved.hasSession, isFalse, reason: 'giữ hồ sơ, đánh dấu cần đăng nhập lại');
    });

    test('should reject adding more than max accounts', () async {
      for (var i = 0; i < TokenStorage.maxAccounts; i++) {
        await session().login('u$i', 'pw');
      }
      expect(() => session().login('u9', 'pw'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'TOO_MANY_ACCOUNTS')));
    });
  });

  group('Nhiều tài khoản — token', () {
    test('should write refreshed token to the account that owns it, not the active one', () async {
      await TokenStorage.saveTokens(account: 'taixe.xeca', token: 't-taixe.xeca-0', refreshToken: 'taixe.xeca.r0', exp: _future());
      await TokenStorage.saveTokens(account: 'taixe.sn01', token: 't-taixe.sn01-0', refreshToken: 'taixe.sn01.r0', exp: 0);
      await TokenStorage.setActive('taixe.xeca');

      await ApiClient.execute('kv.request', 'me', as: 'taixe.sn01');

      expect((await TokenStorage.tokensOf('taixe.sn01'))!.refreshToken, isNot('taixe.sn01.r0'));
      expect((await TokenStorage.tokensOf('taixe.sn01'))!.refreshToken, startsWith('taixe.sn01.'));
      expect((await TokenStorage.tokensOf('taixe.xeca'))!.refreshToken, 'taixe.xeca.r0');
    });

    test('should clear only that account when refresh of a non-active account is rejected', () async {
      await TokenStorage.saveTokens(account: 'taixe.xeca', token: 't-taixe.xeca-0', refreshToken: 'taixe.xeca.r0', exp: _future());
      await TokenStorage.saveTokens(account: 'taixe.sn01', token: 't-taixe.sn01-0', refreshToken: 'taixe.sn01.r0', exp: 0);
      await TokenStorage.setActive('taixe.xeca');
      server.refreshStatus = 401;

      await expectLater(ApiClient.execute('kv.request', 'me', as: 'taixe.sn01'),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'REFRESH_REJECTED')));
      expect(await TokenStorage.tokensOf('taixe.sn01'), isNull);
      expect(await TokenStorage.tokensOf('taixe.xeca'), isNotNull);
      expect(await TokenStorage.activeUsername(), 'taixe.xeca');
    });

    test('should discard result of a request that finishes after switching account', () async {
      await session().login('taixe.xeca', 'pw');
      await session().login('taixe.sn01', 'pw');
      server.holdMe = Completer<void>();

      final pending = ApiClient.execute('kv.request', 'me');
      await Future<void>.delayed(Duration.zero);
      await session().switchTo('taixe.xeca');
      server.holdMe!.complete();

      await expectLater(pending, throwsA(isA<ApiException>().having((e) => e.code, 'code', 'ACCOUNT_SWITCHED')));
    });
  });

  group('Nhiều tài khoản — gỡ', () {
    test('should revoke server session and fall back to the other account when removing the active one', () async {
      await session().login('taixe.xeca', 'pw');
      await session().login('taixe.sn01', 'pw');
      final snRefresh = (await TokenStorage.tokensOf('taixe.sn01'))!.refreshToken;

      expect(await session().removeAccount('taixe.sn01'), isTrue);

      expect(server.logouts, [snRefresh]);
      expect(container.read(sessionProvider).me!.username, 'taixe.xeca');
      expect(container.read(sessionProvider).accounts.map((a) => a.username), ['taixe.xeca']);
    });

    test('should remove every account on logoutAll', () async {
      await session().login('taixe.xeca', 'pw');
      await session().login('taixe.sn01', 'pw');
      await session().logoutAll();

      expect(server.logouts, hasLength(2));
      expect(await TokenStorage.accounts(), isEmpty);
      expect(container.read(sessionProvider).status, SessionStatus.unauthenticated);
    });

    test('should replace previous account when multi-account is disabled (PROD)', () async {
      AppConfig.init(env: Environment.prod);
      await session().login('taixe.xeca', 'pw');
      final xecaRefresh = (await TokenStorage.tokensOf('taixe.xeca'))!.refreshToken;
      await session().login('taixe.sn01', 'pw');

      expect(container.read(sessionProvider).accounts.map((a) => a.username), ['taixe.sn01']);
      expect(server.logouts, [xecaRefresh]);
    });
  });
}
