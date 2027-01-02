import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:city_issue_reporter/core/config/city_runtime.dart';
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

  int recoveryCalls = 0;
  String? recoveryUid;
  String? recoveryEmail;
  String? recoveryError;
  String? linkError;
  final List<String> events = [];

  int verifyCalls = 0;
  int linkCalls = 0;
  int tokenCalls = 0;
  int freshTokenCalls = 0;
  String freshToken = 'fresh-firebase-token';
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
    events.add('link-password');

    if (linkError != null) {
      throw FirebaseAuthException(code: linkError!);
    }

    linkedEmail = email;
    linkedUid = uid;
    return linked;
  }

  @override
  Future<void> verifyExistingPassword({
    required String uid,
    required String email,
    required String password,
  }) async {
    recoveryCalls++;
    recoveryUid = uid;
    recoveryEmail = email;
    events.add('reauthenticate');

    if (recoveryError != null) {
      throw FirebaseAuthException(code: recoveryError!);
    }
  }

  @override
  Future<String> getToken(String uid) async {
    events.add('phone-token');
    tokenCalls++;
    tokenUid = uid;
    return token;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }

  @override
  Future<String> getFreshToken(String uid) async {
    freshTokenCalls++;
    return freshToken;
  }
}

void main() {
  final ticket = List.filled(43, 'A').join();

  int authorizationRequests = 0;
  String? authorizationPhoneHeader;
  String? completionTicket;
  int authorizationStatus = 200;

  http.Response? handleAuthorization(http.Request request) {
    if (request.url.path.endsWith('/auth/authorize-citizen')) {
      authorizationRequests++;
      authorizationPhoneHeader = request.headers['Authorization'];

      return http.Response(
        jsonEncode({
          'authorized': true,
          'registrationAuthorization': ticket,
          'expiresIn': 300,
        }),
        authorizationStatus,
      );
    }

    if (request.url.path.endsWith('/auth/complete-citizen')) {
      completionTicket = request.headers['X-Registration-Authorization'];
    }

    return null;
  }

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
          final authorizationResponse = handleAuthorization(request);

          if (authorizationResponse != null) {
            return authorizationResponse;
          }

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
    authorizationRequests = 0;
    authorizationPhoneHeader = null;
    completionTicket = null;
    authorizationStatus = 200;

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

  for (final fresh in [true, false]) {
    test(
      'Hosted phone registration reauthenticates after server link (new=$fresh)',
      () async {
        gateway.account = RegistrationAccount(
          uid: 'citizen-1',
          phoneNumber: '+962790000000',
          email: null,
          isNew: fresh,
          hasPassword: false,
        );
        final paths = <String>[];
        service = RegistrationAccountService(
          gateway: gateway,
          emulator: false,
          android: true,
          baseUrl: CityRuntime.hostedBackendUrl,
          api: RegistrationApiService(
            clientFactory: () => MockClient((request) async {
              paths.add(request.url.path);
              final payload = jsonDecode(request.body) as Map<String, dynamic>;
              if (request.url.path == '/auth/link-citizen') {
                expect(
                  request.headers['Authorization'],
                  'Bearer firebase-test-token',
                );
                expect(payload['password'], 'Example123!');
                expect(payload.containsKey('uid'), isFalse);
                return http.Response(
                  jsonEncode({
                    'authorized': true,
                    'registrationAuthorization': ticket,
                    'expiresIn': 300,
                  }),
                  200,
                );
              }
              expect(payload.containsKey('password'), isFalse);
              expect(request.headers['X-Registration-Authorization'], ticket);
              return http.Response(body, 200);
            }),
          ),
        );
        expect(await register(), 'citizen-1');
        expect(paths, ['/auth/link-citizen', '/auth/complete-citizen']);
        expect(gateway.linkCalls, 0);
        expect(gateway.recoveryCalls, 1);
      },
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

      expect(authorization, 'Bearer fresh-firebase-token');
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
  group('Interrupted registration recovery', () {
    void existing({
      String uid = 'citizen-1',
      String? email = '0123456789@rasd.invalid',
      String? phone = '+962790000000',
      bool passwordLinked = true,
    }) {
      gateway.account = RegistrationAccount(
        uid: uid,
        phoneNumber: phone,
        email: email,
        isNew: false,
        hasPassword: passwordLinked,
      );
    }

    test('Matching linked account can resume', () async {
      existing();

      final uid = await register();

      expect(uid, 'citizen-1');
      expect(service.completed, isTrue);
      expect(requests, 1);
    });

    test('Recovery never replaces password credentials', () async {
      existing();

      await register();

      expect(gateway.linkCalls, 0);
      expect(gateway.recoveryCalls, 1);
    });

    test('Recovery verifies the original UID', () async {
      existing();

      await register();

      expect(gateway.recoveryUid, 'citizen-1');
      expect(gateway.tokenUid, 'citizen-1');
    });

    test('Recovery verifies the national ID identifier', () async {
      existing();

      await register();

      expect(gateway.recoveryEmail, '0123456789@rasd.invalid');
    });

    test('Phone token captured before password verification', () async {
      existing();

      await register();

      expect(gateway.events, ['phone-token', 'reauthenticate']);
    });

    test('Wrong existing password blocks registration', () async {
      existing();
      gateway.recoveryError = 'wrong-password';

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(requests, 0);
      expect(gateway.linkCalls, 0);
      expect(gateway.signOutCalls, 1);
    });

    test('Invalid credentials cannot recover', () async {
      existing();
      gateway.recoveryError = 'invalid-credential';

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(requests, 0);
      expect(gateway.linkCalls, 0);
    });

    test('UID mismatch during recovery rejected', () async {
      existing();
      gateway.recoveryError = 'user-mismatch';

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(requests, 0);
    });

    test('Another national ID cannot recover account', () async {
      existing(email: '9999999999@rasd.invalid');

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.recoveryCalls, 0);
      expect(gateway.linkCalls, 0);
      expect(requests, 0);
    });

    test('Different phone cannot recover account', () async {
      existing(phone: '+962780000000');

      await expectLater(register(), throwsA(accountError('phone_mismatch')));

      expect(gateway.recoveryCalls, 0);
      expect(requests, 0);
    });

    test('Phone only account remains protected', () async {
      existing(email: null, passwordLinked: false);

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 0);
      expect(gateway.recoveryCalls, 0);
      expect(requests, 0);
    });

    test('Missing password provider rejected', () async {
      existing(passwordLinked: false);

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(requests, 0);
    });

    test('Missing phone token blocks recovery', () async {
      existing();
      gateway.token = '';

      await expectLater(register(), throwsA(accountError('missing_token')));

      expect(gateway.recoveryCalls, 0);
      expect(requests, 0);
    });

    test('Backend conflict does not overwrite credentials', () async {
      existing();
      status = 409;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(service.completed, isFalse);
      expect(gateway.linkCalls, 0);
      expect(gateway.signOutCalls, 1);
    });

    test('Failed recovery releases busy state', () async {
      existing();
      gateway.recoveryError = 'network-request-failed';

      await expectLater(register(), throwsA(accountError('network_error')));

      expect(service.isBusy, isFalse);
      expect(service.completed, isFalse);
    });

    test('Recovery password never sent to backend', () async {
      existing();

      await register();

      expect(sentBody!.containsKey('password'), isFalse);
      expect(sentBody!.containsKey('confirmPassword'), isFalse);
      expect(sentBody!.containsKey('email'), isFalse);
    });

    test('Recovery response must identify citizen', () async {
      existing();

      body = '{"success":true,"uid":"citizen-1","role":"employee"}';

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(service.completed, isFalse);
    });

    test('New signup does not use recovery', () async {
      await register();

      expect(gateway.recoveryCalls, 0);
      expect(gateway.linkCalls, 1);
      expect(requests, 1);
    });
  });
  group('Registration interruption protection', () {
    RegistrationAccount phoneOnly({
      String uid = 'citizen-1',
      String phone = '+962790000000',
    }) {
      return RegistrationAccount(
        uid: uid,
        phoneNumber: phone,
        email: null,
        isNew: false,
        hasPassword: false,
      );
    }

    Future<void> interruptLinking() async {
      gateway.linkError = 'network-request-failed';

      await expectLater(register(), throwsA(accountError('network_error')));

      expect(gateway.linkCalls, 1);
      expect(requests, 0);

      gateway.linkError = null;
      gateway.account = phoneOnly();
    }

    test('New phone account can resume interrupted linking', () async {
      await interruptLinking();

      final uid = await register();

      expect(uid, 'citizen-1');
      expect(gateway.linkCalls, 2);
      expect(requests, 1);
      expect(service.completed, isTrue);
    });

    test('Unknown phone-only account remains rejected', () async {
      gateway.account = phoneOnly();

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 0);
      expect(requests, 0);
    });

    test('Different UID cannot reuse pending registration', () async {
      await interruptLinking();

      gateway.account = phoneOnly(uid: 'another-user');

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 1);
      expect(requests, 0);
    });

    test('Different phone cannot reuse pending registration', () async {
      await interruptLinking();

      gateway.account = phoneOnly(phone: '+962780000000');

      await expectLater(
        register(phone: '0780000000'),
        throwsA(accountError('existing_account')),
      );

      expect(gateway.linkCalls, 1);
      expect(requests, 0);
    });

    test('Different National ID cannot reuse pending account', () async {
      await interruptLinking();

      const different = CitizenIdentity(
        firstName: 'Test',
        lastName: 'Citizen',
        nationalId: '9999999999',
        dateOfBirth: '2000-05-15',
      );

      await expectLater(
        service.completeRegistration(
          identity: different,
          phoneNumber: '0790000000',
          password: 'Example123!',
          confirmPassword: 'Example123!',
          credential: credential,
        ),
        throwsA(accountError('existing_account')),
      );

      expect(gateway.linkCalls, 1);
      expect(requests, 0);
    });

    test('New service cannot inherit pending account', () async {
      await interruptLinking();

      createService();

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 1);
      expect(requests, 0);
    });

    test('Existing credentials protected after interruption', () async {
      await interruptLinking();

      gateway.account = const RegistrationAccount(
        uid: 'citizen-1',
        phoneNumber: '+962790000000',
        email: 'different@rasd.invalid',
        isNew: false,
        hasPassword: true,
      );

      await expectLater(register(), throwsA(accountError('existing_account')));

      expect(gateway.linkCalls, 1);
      expect(requests, 0);
    });

    test('Lost response retries same registration exactly once', () async {
      final bodies = <String>[];
      final tokens = <String?>[];

      service = RegistrationAccountService(
        gateway: gateway,
        emulator: false,
        android: false,
        baseUrl: baseUrl,
        api: RegistrationApiService(
          clientFactory: () => MockClient((request) async {
            final authorizationResponse = handleAuthorization(request);

            if (authorizationResponse != null) {
              return authorizationResponse;
            }

            bodies.add(request.body);
            tokens.add(request.headers['Authorization']);

            if (bodies.length == 1) {
              throw http.ClientException('connection interrupted');
            }

            return http.Response(body, 200);
          }),
        ),
      );

      final uid = await register();

      expect(uid, 'citizen-1');
      expect(bodies.length, 2);
      expect(bodies.first, bodies.last);
      expect(tokens.first, tokens.last);
      expect(gateway.linkCalls, 1);
      expect(gateway.verifyCalls, 1);
      expect(service.completed, isTrue);
    });

    test('Temporary backend outage can recover', () async {
      int attempts = 0;

      service = RegistrationAccountService(
        gateway: gateway,
        emulator: false,
        android: false,
        baseUrl: baseUrl,
        api: RegistrationApiService(
          clientFactory: () => MockClient((request) async {
            final authorizationResponse = handleAuthorization(request);

            if (authorizationResponse != null) {
              return authorizationResponse;
            }

            attempts++;

            if (attempts == 1) {
              return http.Response('Unavailable', 503);
            }

            return http.Response(body, 200);
          }),
        ),
      );

      await register();

      expect(attempts, 2);
      expect(gateway.linkCalls, 1);
      expect(service.completed, isTrue);
    });

    test('Persistent backend outage stops after two attempts', () async {
      status = 503;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(requests, 2);
      expect(gateway.linkCalls, 1);
      expect(service.completed, isFalse);
      expect(service.isBusy, isFalse);
    });

    for (final responseCode in [400, 401, 403, 409, 422, 429]) {
      test('HTTP $responseCode never retried', () async {
        status = responseCode;

        await expectLater(register(), throwsA(isA<RegistrationApiException>()));

        expect(requests, 1);
        expect(gateway.linkCalls, 1);
        expect(service.completed, isFalse);
      });
    }
  });
  group('Phone authentication token preservation', () {
    test('New registration captures token before linking', () async {
      await register();

      expect(gateway.events, ['phone-token', 'link-password']);

      expect(gateway.tokenCalls, 1);
      expect(gateway.linkCalls, 1);
      expect(requests, 1);
    });

    test('No password linking without phone token', () async {
      gateway.token = '';

      await expectLater(register(), throwsA(accountError('missing_token')));

      expect(gateway.linkCalls, 0);
      expect(requests, 0);
      expect(gateway.signOutCalls, 1);
    });

    test('Original phone token reaches authorization endpoint', () async {
      gateway.token = 'original-phone-token';

      await register();

      expect(authorizationPhoneHeader, 'Bearer original-phone-token');
      expect(authorization, 'Bearer fresh-firebase-token');
      expect(gateway.tokenCalls, 1);
    });

    test('Phone token excluded from request body', () async {
      gateway.token = 'private-phone-token';

      await register();

      expect(jsonEncode(sentBody), isNot(contains('private-phone-token')));
    });

    test('Incorrect phone prevents token retrieval', () async {
      await expectLater(
        register(phone: '0780000000'),
        throwsA(accountError('phone_mismatch')),
      );

      expect(gateway.tokenCalls, 0);
      expect(gateway.linkCalls, 0);
    });

    test('Backend authentication rejection is preserved', () async {
      status = 401;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(requests, 1);
      expect(service.completed, isFalse);
      expect(gateway.signOutCalls, 1);
    });

    test('Backend phone verification rejection is preserved', () async {
      status = 403;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(requests, 1);
      expect(service.completed, isFalse);
      expect(gateway.signOutCalls, 1);
    });
  });
  group('Single OTP authorization workflow', () {
    test('Authorization issued exactly once', () async {
      await register();

      expect(authorizationRequests, 1);
      expect(requests, 1);
    });

    test('Phone token authorizes registration', () async {
      gateway.token = 'verified-phone-token';

      await register();

      expect(authorizationPhoneHeader, 'Bearer verified-phone-token');

      expect(authorization, 'Bearer fresh-firebase-token');
    });

    test('Temporary authorization forwarded', () async {
      await register();

      expect(completionTicket, ticket);
    });

    test('Fresh Firebase token retrieved once', () async {
      await register();

      expect(gateway.tokenCalls, 1);
      expect(gateway.freshTokenCalls, 1);
      expect(gateway.linkCalls, 1);
    });

    test('Only one phone verification', () async {
      await register();

      expect(gateway.verifyCalls, 1);
    });

    for (final responseCode in [401, 403, 409, 503]) {
      test('Authorization HTTP $responseCode blocks linking', () async {
        authorizationStatus = responseCode;

        await expectLater(register(), throwsA(isA<RegistrationApiException>()));

        expect(gateway.linkCalls, 0);
        expect(gateway.freshTokenCalls, 0);
        expect(requests, 0);
        expect(gateway.signOutCalls, 1);
      });
    }

    test('Missing fresh token prevents completion', () async {
      gateway.freshToken = '';

      await expectLater(register(), throwsA(accountError('missing_token')));

      expect(gateway.linkCalls, 1);
      expect(requests, 0);
    });

    test('Authorization excluded from JSON body', () async {
      await register();

      expect(jsonEncode(sentBody), isNot(contains(ticket)));

      expect(sentBody!.containsKey('registrationAuthorization'), isFalse);
    });

    test('Completion retry does not repeat authentication', () async {
      status = 503;

      await expectLater(register(), throwsA(isA<RegistrationApiException>()));

      expect(gateway.verifyCalls, 1);
      expect(gateway.linkCalls, 1);
      expect(gateway.freshTokenCalls, 1);
      expect(authorizationRequests, 1);
      expect(requests, 2);
    });
  });
}
