import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:city_issue_reporter/core/services/registration_api_service.dart';

void main() {
  const identity = CitizenIdentity(
    firstName: 'Test',
    lastName: 'Citizen',
    nationalId: '0123456789',
    dateOfBirth: '2000-05-15',
  );

  const baseUrl = 'https://api.example.com';

  RegistrationApiService service(
    Future<http.Response> Function(http.Request) handler,
  ) {
    return RegistrationApiService(clientFactory: () => MockClient(handler));
  }

  Future<void> verify(RegistrationApiService api) {
    return api.verifyCitizen(
      identity: identity,
      emulator: false,
      android: false,
      baseUrl: baseUrl,
    );
  }

  Future<void> complete(
    RegistrationApiService api, {
    String token = 'test-token',
    String uid = 'citizen-uid',
  }) {
    return api.completeCitizen(
      identity: identity,
      phoneNumber: '0790000000',
      token: token,
      uid: uid,
      emulator: false,
      android: false,
      baseUrl: baseUrl,
    );
  }

  Matcher registrationError(String code) {
    return isA<RegistrationApiException>().having(
      (error) => error.code,
      'code',
      code,
    );
  }

  group('Citizen identity', () {
    test('Only four government fields', () {
      expect(identity.toJson().keys.toSet(), {
        'firstName',
        'lastName',
        'nationalId',
        'dateOfBirth',
      });
    });

    test('Leading zero preserved', () {
      expect(identity.toJson()['nationalId'], '0123456789');
    });

    test('Arabic names supported', () {
      const arabic = CitizenIdentity(
        firstName: '\u0623\u062d\u0645\u062f',
        lastName: '\u0639\u0644\u064a',
        nationalId: '0123456789',
        dateOfBirth: '2000-05-15',
      );

      expect(arabic.toJson()['firstName'], arabic.firstName);
    });

    for (final id in ['123', '12345678901', '123456789A', '']) {
      test('Reject invalid National ID $id', () {
        final invalid = CitizenIdentity(
          firstName: 'Test',
          lastName: 'Citizen',
          nationalId: id,
          dateOfBirth: '2000-05-15',
        );

        expect(
          invalid.toJson,
          throwsA(registrationError('invalid_national_id')),
        );
      });
    }

    for (final date in ['2025-02-30', '15/05/2000', '2999-01-01', '']) {
      test('Reject invalid DOB $date', () {
        final invalid = CitizenIdentity(
          firstName: 'Test',
          lastName: 'Citizen',
          nationalId: '0123456789',
          dateOfBirth: date,
        );

        expect(
          invalid.toJson,
          throwsA(registrationError('invalid_birth_date')),
        );
      });
    }
  });

  group('Phone normalization', () {
    for (final phone in [
      '0790000000',
      '079 000 0000',
      '079-000-0000',
      '962790000000',
      '00962790000000',
      '+962790000000',
    ]) {
      test('Normalize $phone', () {
        expect(RegistrationApiService.normalizePhone(phone), '+962790000000');
      });
    }

    test('International phone preserved', () {
      expect(
        RegistrationApiService.normalizePhone('+491234567890'),
        '+491234567890',
      );
    });

    for (final phone in ['', '123', 'invalid', '+0123456789']) {
      test('Reject invalid phone $phone', () {
        expect(
          () => RegistrationApiService.normalizePhone(phone),
          throwsA(registrationError('invalid_phone')),
        );
      });
    }
  });

  group('Government verification API', () {
    test('Correct request and endpoint', () async {
      final api = service((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/auth/verify-citizen');
        expect(request.followRedirects, isFalse);
        expect(request.headers.containsKey('Authorization'), isFalse);

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body, identity.toJson());
        expect(body.containsKey('password'), isFalse);
        expect(body.containsKey('role'), isFalse);
        expect(body.containsKey('phoneNumber'), isFalse);

        return http.Response('{"verified":true}', 200);
      });

      await verify(api);
    });

    test('Rejected verification', () async {
      final api = service(
        (_) async => http.Response('{"verified":false}', 200),
      );

      await expectLater(
        verify(api),
        throwsA(registrationError('identity_rejected')),
      );
    });

    test('Malformed JSON rejected', () async {
      final api = service((_) async => http.Response('invalid', 200));

      await expectLater(
        verify(api),
        throwsA(registrationError('invalid_response')),
      );
    });

    test('API prefix preserved', () {
      final endpoint = RegistrationApiService.buildEndpoint(
        emulator: false,
        android: false,
        baseUrl: '$baseUrl/api/v1',
        completion: false,
      );

      expect(endpoint.path, '/api/v1/auth/verify-citizen');
    });
  });

  group('Registration completion API', () {
    test('Correct token and request fields', () async {
      final api = service((request) async {
        expect(request.url.path, '/auth/complete-citizen');
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(request.followRedirects, isFalse);

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body.length, 5);
        expect(body['phoneNumber'], '+962790000000');
        expect(body.containsKey('password'), isFalse);
        expect(body.containsKey('token'), isFalse);
        expect(body.containsKey('role'), isFalse);
        expect(body.containsKey('uid'), isFalse);

        return http.Response(
          '{"success":true,"uid":"citizen-uid","role":"citizen"}',
          200,
        );
      });

      await complete(api);
    });

    test('Employee role rejected', () async {
      final api = service(
        (_) async => http.Response(
          '{"success":true,"uid":"citizen-uid","role":"employee"}',
          200,
        ),
      );

      await expectLater(
        complete(api),
        throwsA(registrationError('invalid_response')),
      );
    });

    test('Wrong UID rejected', () async {
      final api = service(
        (_) async => http.Response(
          '{"success":true,"uid":"other","role":"citizen"}',
          200,
        ),
      );

      await expectLater(
        complete(api),
        throwsA(registrationError('invalid_response')),
      );
    });

    test('Missing token rejected', () async {
      final api = service((_) async {
        fail('Network request must not occur');
      });

      await expectLater(
        complete(api, token: ''),
        throwsA(registrationError('authentication_required')),
      );
    });

    test('Missing UID rejected', () async {
      final api = service((_) async {
        fail('Network request must not occur');
      });

      await expectLater(
        complete(api, uid: ''),
        throwsA(registrationError('authentication_required')),
      );
    });
  });

  group('Registration error handling', () {
    const errors = {
      400: 'identity_rejected',
      401: 'authentication_required',
      403: 'verification_required',
      409: 'registration_conflict',
      422: 'invalid_request',
      429: 'rate_limited',
      503: 'service_unavailable',
      500: 'request_failed',
      302: 'request_failed',
    };

    for (final entry in errors.entries) {
      test('HTTP ${entry.key} handled', () async {
        final api = service(
          (_) async => http.Response('private error', entry.key),
        );

        await expectLater(verify(api), throwsA(registrationError(entry.value)));
      });
    }

    test('Network failure handled', () async {
      final api = service((_) async {
        throw http.ClientException('connection failed');
      });

      await expectLater(
        verify(api),
        throwsA(registrationError('network_error')),
      );
    });
  });
  group('Temporary registration authorization API', () {
    final ticket = List.filled(43, 'A').join();

    Future<String> authorize(RegistrationApiService api) {
      return api.authorizeCitizen(
        identity: identity,
        phoneNumber: '0790000000',
        token: 'phone-token',
        emulator: false,
        android: false,
        baseUrl: baseUrl,
      );
    }

    test('Correct authorization endpoint and body', () async {
      final api = service((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/auth/authorize-citizen');
        expect(request.headers['Authorization'], 'Bearer phone-token');
        expect(request.followRedirects, isFalse);

        final data = jsonDecode(request.body) as Map<String, dynamic>;

        expect(data.length, 5);
        expect(data['phoneNumber'], '+962790000000');
        expect(data.containsKey('password'), isFalse);
        expect(data.containsKey('role'), isFalse);

        return http.Response(
          jsonEncode({
            'authorized': true,
            'registrationAuthorization': ticket,
            'expiresIn': 300,
          }),
          200,
        );
      });

      expect(await authorize(api), ticket);
    });

    for (final invalid in [
      '',
      'short',
      'invalid-ticket',
      '!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!',
    ]) {
      test('Reject malformed authorization $invalid', () async {
        final api = service(
          (_) async => http.Response(
            jsonEncode({
              'authorized': true,
              'registrationAuthorization': invalid,
              'expiresIn': 300,
            }),
            200,
          ),
        );

        await expectLater(
          authorize(api),
          throwsA(registrationError('invalid_authorization_response')),
        );
      });
    }

    for (final duration in [-1, 0, 301, 3600]) {
      test('Reject invalid expiration $duration', () async {
        final api = service(
          (_) async => http.Response(
            jsonEncode({
              'authorized': true,
              'registrationAuthorization': ticket,
              'expiresIn': duration,
            }),
            200,
          ),
        );

        await expectLater(
          authorize(api),
          throwsA(registrationError('invalid_authorization_response')),
        );
      });
    }

    test('Authorization rejection handled', () async {
      final api = service((_) async => http.Response('{}', 403));

      await expectLater(
        authorize(api),
        throwsA(registrationError('verification_required')),
      );
    });

    test('Missing authorization rejected', () async {
      final api = service(
        (_) async => http.Response('{"authorized":true,"expiresIn":300}', 200),
      );

      await expectLater(
        authorize(api),
        throwsA(registrationError('invalid_authorization_response')),
      );
    });

    test('Authorization transmitted through header', () async {
      final api = service((request) async {
        expect(request.headers['X-Registration-Authorization'], ticket);

        expect(request.headers['Authorization'], 'Bearer fresh-token');

        expect(request.body, isNot(contains(ticket)));

        return http.Response(
          '{"success":true,"uid":"citizen-uid","role":"citizen"}',
          200,
        );
      });

      await api.completeCitizen(
        identity: identity,
        phoneNumber: '0790000000',
        token: 'fresh-token',
        uid: 'citizen-uid',
        registrationAuthorization: ticket,
        emulator: false,
        android: false,
        baseUrl: baseUrl,
      );
    });

    test('Malformed authorization rejected locally', () async {
      final api = service((_) async {
        fail('Network request must not occur');
      });

      await expectLater(
        api.completeCitizen(
          identity: identity,
          phoneNumber: '0790000000',
          token: 'fresh-token',
          uid: 'citizen-uid',
          registrationAuthorization: 'invalid',
          emulator: false,
          android: false,
          baseUrl: baseUrl,
        ),
        throwsA(registrationError('invalid_registration_authorization')),
      );
    });
  });
}
