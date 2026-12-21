import 'dart:convert';

import 'package:city_issue_reporter/core/services/password_recovery_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'registration_otp_service_test.dart' show FakeOtpGateway;

void main() {
  late FakeOtpGateway gateway;
  late PasswordRecoveryService recovery;
  late List<http.Request> calls;
  late bool newUser;
  late int status;
  setUp(() {
    gateway = FakeOtpGateway();
    calls = [];
    newUser = false;
    status = 204;
    recovery = PasswordRecoveryService(
      gateway,
      MockClient((request) async {
        calls.add(request);
        if (request.url.path == '/auth/recovery-session') {
          return http.Response('', status);
        }
        if (request.url.path.endsWith(':update')) {
          return http.Response('{"localId":"u"}', 200);
        }
        return http.Response(
          jsonEncode({
            'localId': 'u',
            'idToken': 'test-token',
            'isNewUser': newUser,
            'phoneNumber': '+962790000000',
          }),
          200,
        );
      }),
      'test-key',
    );
  });
  tearDown(() => recovery.dispose());
  Future<void> send() async {
    final sent = recovery.send('0790000000');
    gateway.sent('challenge', 1);
    expect(await sent, isTrue);
  }

  test(
    'manual phone session is checked twice and password only goes to Firebase',
    () async {
      await send();
      expect(await recovery.send('0790000000'), isFalse);
      await recovery.verify('012345');
      await recovery.reset('Test-only9!');
      expect(calls, hasLength(4));
      expect(jsonDecode(calls.first.body), {
        'sessionInfo': 'challenge',
        'code': '012345',
        'operation': 'REAUTH',
      });
      for (final i in [1, 2]) {
        expect(calls[i].url.path, '/auth/recovery-session');
        expect(calls[i].body, isEmpty);
        expect(calls[i].headers['Authorization'], 'Bearer test-token');
      }
      expect(calls.last.url.host, 'identitytoolkit.googleapis.com');
      expect(jsonDecode(calls.last.body)['password'], 'Test-only9!');
      await expectLater(recovery.reset('Test-only9!'), throwsStateError);
      expect(calls, hasLength(4));
    },
  );
  test('no code or invalid code never reaches the network', () async {
    await expectLater(recovery.reset('Test-only9!'), throwsStateError);
    await send();
    await expectLater(recovery.verify('123'), throwsStateError);
    expect(calls, isEmpty);
  });
  test('reject new accounts', () async {
    newUser = true;
    await send();
    await expectLater(recovery.verify('012345'), throwsStateError);
    expect(calls, hasLength(1));
  });
  test('unlinked account cannot proceed', () async {
    status = 403;
    await send();
    await expectLater(recovery.verify('012345'), throwsStateError);
    await expectLater(recovery.reset('Test-only9!'), throwsStateError);
    expect(calls, hasLength(2));
  });
  test('expired grant blocks password update', () async {
    await send();
    await recovery.verify('012345');
    status = 403;
    await expectLater(recovery.reset('Test-only9!'), throwsStateError);
    expect(calls, hasLength(3));
  });
  test('failed delivery ignores late callbacks', () async {
    final sent = recovery.send('0790000000');
    gateway.failure('error');
    gateway.sent('late', 1);
    expect(await sent, isFalse);
    await expectLater(recovery.verify('012345'), throwsStateError);
    expect(calls, isEmpty);
  });
}
