import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:city_issue_reporter/core/services/session_api_service.dart';

void main() {
  const uid = 'test-uid';

  http.Response response(Map<String, dynamic> data, [int status = 200]) =>
      http.Response(jsonEncode(data), status);

  Map<String, dynamic> valid(String role) => {
    'success': true,
    'uid': uid,
    'role': role,
  };

  Matcher errorCode(String code) =>
      isA<SessionApiException>().having((e) => e.code, 'code', code);

  group('Trusted session verification', () {
    test('Citizen accepted', () {
      final result = SessionApiService.parseResponse(
        response(valid('citizen')),
        uid,
      );

      expect(result.role, 'citizen');
      expect(result.uid, uid);
    });

    test('Employee accepted', () {
      final result = SessionApiService.parseResponse(
        response(valid('employee')),
        uid,
      );

      expect(result.role, 'employee');
    });

    test('Administrator rejected', () {
      expect(
        () => SessionApiService.parseResponse(response(valid('admin')), uid),
        throwsA(errorCode('invalid_role')),
      );
    });

    test('Missing role rejected', () {
      expect(
        () => SessionApiService.parseResponse(
          response({'success': true, 'uid': uid}),
          uid,
        ),
        throwsA(errorCode('invalid_role')),
      );
    });

    test('Incorrect UID rejected', () {
      expect(
        () => SessionApiService.parseResponse(
          response(valid('citizen')),
          'another-user',
        ),
        throwsA(errorCode('invalid_session')),
      );
    });

    test('Empty UID rejected', () {
      expect(
        () => SessionApiService.parseResponse(response(valid('citizen')), ''),
        throwsA(errorCode('invalid_session')),
      );
    });

    test('Unsuccessful response rejected', () {
      final data = valid('employee');
      data['success'] = false;

      expect(
        () => SessionApiService.parseResponse(response(data), uid),
        throwsA(errorCode('invalid_session')),
      );
    });

    test('Invalid JSON rejected', () {
      expect(
        () =>
            SessionApiService.parseResponse(http.Response('invalid', 200), uid),
        throwsA(errorCode('invalid_response')),
      );
    });

    test('Unauthorized rejected', () {
      expect(
        () => SessionApiService.parseResponse(response({}, 401), uid),
        throwsA(errorCode('unauthorized')),
      );
    });

    test('Forbidden rejected', () {
      expect(
        () => SessionApiService.parseResponse(response({}, 403), uid),
        throwsA(errorCode('access_denied')),
      );
    });

    for (final status in [301, 302, 404, 500, 503]) {
      test('HTTP $status rejected', () {
        expect(
          () => SessionApiService.parseResponse(response({}, status), uid),
          throwsA(errorCode('service_unavailable')),
        );
      });
    }

    test('Production HTTPS endpoint', () {
      final uri = SessionApiService.buildEndpoint(
        emulator: false,
        android: true,
        baseUrl: 'https://example.com',
      );

      expect(uri.toString(), 'https://example.com/auth/session');
    });

    test('Preserves API path prefix', () {
      final uri = SessionApiService.buildEndpoint(
        emulator: false,
        android: false,
        baseUrl: 'https://example.com/api/',
      );

      expect(uri.toString(), 'https://example.com/api/auth/session');
    });

    test('Android emulator endpoint', () {
      final uri = SessionApiService.buildEndpoint(
        emulator: true,
        android: true,
        baseUrl: '',
      );

      expect(uri.host, '10.0.2.2');
      expect(uri.port, 8000);
    });

    test('Desktop emulator endpoint', () {
      final uri = SessionApiService.buildEndpoint(
        emulator: true,
        android: false,
        baseUrl: '',
      );

      expect(uri.host, '127.0.0.1');
    });

    for (final url in [
      '',
      'http://example.com',
      'https://user:pass@example.com',
      'https://example.com?key=test',
      'https://example.com#invalid',
    ]) {
      test('Unsafe endpoint rejected: $url', () {
        expect(
          () => SessionApiService.buildEndpoint(
            emulator: false,
            android: true,
            baseUrl: url,
          ),
          throwsA(errorCode('invalid_backend_url')),
        );
      });
    }

    test('Token sent only in authorization header', () async {
      final service = SessionApiService(
        clientFactory: () => MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.headers['Authorization'], 'Bearer test-token');
          expect(request.url.query, isEmpty);
          expect(request.followRedirects, isFalse);

          return response(valid('citizen'));
        }),
      );

      final result = await service.verify(
        token: 'test-token',
        uid: uid,
        emulator: false,
        android: false,
        baseUrl: 'https://example.com',
      );

      expect(result.role, 'citizen');
    });

    test('Missing credentials rejected', () async {
      final service = SessionApiService();

      await expectLater(
        service.verify(
          token: '',
          uid: uid,
          emulator: false,
          android: false,
          baseUrl: 'https://example.com',
        ),
        throwsA(errorCode('missing_credentials')),
      );
    });

    test('Network failure handled', () async {
      final service = SessionApiService(
        clientFactory: () => MockClient((request) async {
          throw http.ClientException('Network unavailable');
        }),
      );

      await expectLater(
        service.verify(
          token: 'synthetic',
          uid: uid,
          emulator: false,
          android: false,
          baseUrl: 'https://example.com',
        ),
        throwsA(errorCode('network_error')),
      );
    });

    test('Timeout handled', () async {
      final service = SessionApiService(
        clientFactory: () => MockClient((request) async {
          throw TimeoutException('Timeout');
        }),
      );

      await expectLater(
        service.verify(
          token: 'synthetic',
          uid: uid,
          emulator: false,
          android: false,
          baseUrl: 'https://example.com',
        ),
        throwsA(errorCode('timeout')),
      );
    });
  });
}
