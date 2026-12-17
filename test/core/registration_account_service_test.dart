import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:city_issue_reporter/core/services/registration_account_service.dart';
import 'package:city_issue_reporter/core/services/registration_api_service.dart';

class FakeAccountGateway implements RegistrationAccountGateway {
  RegistrationAccount account = const RegistrationAccount(
    uid: 'citizen-1',
    phoneNumber: '+962790000000',
    email: null,
    isNew: true,
    hasPassword: false,
  );

  RegistrationAccount linked = const RegistrationAccount(
    uid: 'citizen-1',
    phoneNumber: '+962790000000',
    email: '0123456789@rasd.invalid',
    isNew: false,
    hasPassword: true,
  );

  String token = 'firebase-test-token';

  String? linkedEmail;
  String? linkedUid;
  String? tokenUid;
  String? authError;

  int verifyCalls = 0;
  int linkCalls = 0;
  int tokenCalls = 0;
  int signOutCalls = 0;

  Completer<void>? blocker;

  @override
  Future<RegistrationAccount> verifyPhone(
    PhoneAuthCredential credential,
  ) async {
    verifyCalls++;

    if (blocker != null) {
      await blocker!.future;
    }

    if (authError != null) {
      throw FirebaseAuthException(code: authError!);
    }

    return account;
  }

  @override
  Future<RegistrationAccount> linkPassword({
    required String uid,
    required String email,
    required String password,
  }) async {
    linkCalls++;
    linkedEmail = email;
    linkedUid = uid;
    return linked;
  }

  @override
  Future<String> getToken(String uid) async {
    tokenCalls++;
    tokenUid = uid;
    return token;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

void main() {
  const identity = CitizenIdentity(
    firstName: 'Test',
    lastName: 'Citizen',
    nationalId: '0123456789',
    dateOfBirth: '2000-05-15',
  );

  late FakeAccountGateway gateway;
  late RegistrationAccountService service;
  late PhoneAuthCredential credential;

  late int requests;
  late int status;
  late String body;
  late String baseUrl;

  Map<String, dynamic>? sentBody;
  String? authorization;

  void createService() {
    service = RegistrationAccountService(
      gateway: gateway,
      api: RegistrationApiService(
        clientFactory: () => MockClient((request) async {
          requests++;

          sentBody = jsonDecode(request.body) as Map<String, dynamic>;

          authorization = request.headers['Authorization'];

          return http.Response(body, status);
        }),
      ),
      emulator: false,
      android: false,
      baseUrl: baseUrl,
    );
  }

  setUp(() {
    gateway = FakeAccountGateway();

    requests = 0;
    status = 200;
    baseUrl = 'https://api.example.com';

    body = '{"success":true,"uid":"citizen-1","role":"citizen"}';

    sentBody = null;
    authorization = null;

    credential = PhoneAuthProvider.credential(
      verificationId: 'test-verification',
      smsCode: '123456',
    );

    createService();
  });

  Future<String> register({
    String password = 'Example123!',
    String confirmation = 'Example123!',
    String phone = '0790000000',
  }) {
    return service.completeRegistration(
      identity: identity,
      phoneNumber: phone,
      password: password,
      confirmPassword: confirmation,
      credential: credential,
    );
  }

  Matcher accountError(String code) {
    return isA<RegistrationAccountException>().having(
      (error) => error.code,
      'code',
      code,
    );
  }

  group('National ID credentials', () {
    test('Correct internal email mapping', () {
      expect(
        RegistrationAccountService.internalEmail('0123456789'),
        '0123456789@rasd.invalid',
      );
    });

    for (final value in ['', '123', '12345678901', '123456789A']) {
      test('Reject invalid national ID $value', () {
        expect(
          () => RegistrationAccountService.internalEmail(value),
          throwsA(accountError('invalid_national_id')),
        );
      });
    }

    test('Short password rejected before authentication', () async {
      await expectLater(
        register(password: '123', confirmation: '123'),
        throwsA(accountError('invalid_password')),
      );

      expect(gateway.verifyCalls, 0);
    });

    test('Password mismatch rejected', () async {
      await expectLater(
        register(confirmation: 'Different123!'),
        throwsA(accountError('password_mismatch')),
      );

      expect(gateway.verifyCalls, 0);
    });

    test('Whitespace password rejected', () async {
      await expectLater(
        register(password: '        ', confirmation: '        '),
        throwsA(accountError('invalid_password')),
      );
    });
  });

  group('Account linking', () {
    test('Successful registration', () async {
      final uid = await register();

      expect(uid, 'citizen-1');
      expect(service.completed, isTrue);
      expect(service.isBusy, isFalse);
      expect(requests, 1);
    });

    test('Same UID used throughout registration', () async {
      await register();

      expect(gateway.linkedUid, 'citizen-1');
      expect(gateway.tokenUid, 'citizen-1');
    });

    test('Correct national ID credential linked', () async {
      await register();

      expect(gateway.linkedEmail, '0123456789@rasd.invalid');
    });

    test('Password never sent to backend', () async {
      await register();

      expect(sentBody!.containsKey('password'), isFalse);
      expect(sentBody!.containsKey('confirmPassword'), isFalse);
    });

    test('Role is never supplied by client', () async {
      await register();

      expect(sentBody!.containsKey('role'), isFalse);
      expect(sentBody!.containsKey('uid'), isFalse);
    });

    test('Token sent through authorization header', () async {
      await register();

      expect(authorization, 'Bearer firebase-test-token');
      expect(sentBody!.containsKey('token'), isFalse);
    });

    test('Normalized phone sent to backend', () async {
      await register();

      expect(sentBody!['phoneNumber'], '+962790000000');
    });

    test('Existing account cannot receive new credentials', () async {
      gateway.account = const RegistrationAccount(
        uid: 'existing',
        phoneNumber: '+962790000000',
        email: null,
        isNew: false,
        hasPassword: false,
      );

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 0);
      expect(requests, 0);
      expect(gateway.signOutCalls, 1);
    });

    test('Existing email protected', () async {
      gateway.account = const RegistrationAccount(
        uid: 'existing',
        phoneNumber: '+962790000000',
        email: 'existing@example.com',
        isNew: true,
        hasPassword: false,
      );

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 0);
    });

    test('Existing password protected', () async {
      gateway.account = const RegistrationAccount(
        uid: 'existing',
        phoneNumber: '+962790000000',
        email: null,
        isNew: true,
        hasPassword: true,
      );

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 0);
    });

    test('Incorrect verified phone rejected', () async {
      await expectLater(
        register(phone: '0780000000'),
        throwsA(accountError('phone_mismatch')),
      );

      expect(gateway.linkCalls, 0);
      expect(requests, 0);
    });

    test('Changed UID rejected', () async {
      gateway.linked = const RegistrationAccount(
        uid: 'different-user',
        phoneNumber: '+962790000000',
        email: '0123456789@rasd.invalid',
        isNew: false,
        hasPassword: true,
      );

      await expectLater(register(), throwsA(accountError('session_changed')));

      expect(requests, 0);
    });

    test('Wrong email after linking rejected', () async {
      gateway.linked = const RegistrationAccount(
        uid: 'citizen-1',
        phoneNumber: '+962790000000',
        email: 'wrong@rasd.invalid',
        isNew: false,
        hasPassword: true,
      );

      await expectLater(register(), throwsA(accountError('link_failed')));

      expect(requests, 0);
    });

    test('Missing token rejected', () async {
      gateway.token = '';

      await expectLater(register(), throwsA(accountError('missing_token')));

      expect(requests, 0);
    });

    test('Unsafe backend rejected before account creation', () async {
      baseUrl = 'http://example.com';

      createService();

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(gateway.verifyCalls, 0);
    });

    test('Duplicate registration submission rejected', () async {
      await register();

      await expectLater(register(), throwsA(accountError('already_completed')));

      expect(requests, 1);
    });

    test('Concurrent submission blocked', () async {
      gateway.blocker = Completer<void>();

      final first = register();

      await expectLater(
        register(),
        throwsA(accountError('request_in_progress')),
      );

      gateway.blocker!.complete();

      await first;

      expect(gateway.verifyCalls, 1);
      expect(requests, 1);
    });

    test('Registration session signed out after success', () async {
      await register();

      expect(gateway.signOutCalls, 1);
    });

    test('Backend conflict handled', () async {
      status = 409;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(service.completed, isFalse);
      expect(service.isBusy, isFalse);
      expect(gateway.signOutCalls, 1);
    });

    test('Backend unavailable handled', () async {
      status = 503;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(service.completed, isFalse);
      expect(gateway.signOutCalls, 1);
    });

    test('Employee role response rejected', () async {
      body = '{"success":true,"uid":"citizen-1","role":"employee"}';

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(service.completed, isFalse);
    });
  });

  group('Firebase failures', () {
    const failures = {
      'invalid-verification-code': 'incorrect_code',
      'session-expired': 'expired_code',
      'email-already-in-use': 'existing_account',
      'credential-already-in-use': 'existing_account',
      'weak-password': 'invalid_password',
      'network-request-failed': 'network_error',
      'too-many-requests': 'rate_limited',
      'operation-not-allowed': 'provider_disabled',
      'unknown': 'authentication_failed',
    };

    for (final entry in failures.entries) {
      test('Handle ${entry.key}', () async {
        gateway.authError = entry.key;

        await expectLater(register(), throwsA(accountError(entry.value)));

        expect(gateway.linkCalls, 0);
        expect(requests, 0);
        expect(service.isBusy, isFalse);
        expect(gateway.signOutCalls, 1);
      });
    }
  });
}
