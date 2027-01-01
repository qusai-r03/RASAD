import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/city_runtime.dart';
import 'session_api_service.dart';

class RegistrationApiException implements Exception {
  final String code;

  const RegistrationApiException(this.code);

  @override
  String toString() => 'RegistrationApiException($code)';
}

class CitizenIdentity {
  final String firstName;
  final String lastName;
  final String nationalId;
  final String dateOfBirth;

  const CitizenIdentity({
    required this.firstName,
    required this.lastName,
    required this.nationalId,
    required this.dateOfBirth,
  });

  Map<String, String> toJson() {
    final first = firstName.trim().replaceAll(RegExp(r'\s+'), ' ');
    final last = lastName.trim().replaceAll(RegExp(r'\s+'), ' ');

    if (first.isEmpty ||
        last.isEmpty ||
        first.length > 100 ||
        last.length > 100) {
      throw const RegistrationApiException('invalid_name');
    }

    if (!RegExp(r'^[0-9]{10}$').hasMatch(nationalId)) {
      throw const RegistrationApiException('invalid_national_id');
    }

    if (!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(dateOfBirth)) {
      throw const RegistrationApiException('invalid_birth_date');
    }

    final parsed = DateTime.tryParse(dateOfBirth);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (parsed == null ||
        parsed.year < 1 ||
        parsed.toIso8601String().split('T').first != dateOfBirth ||
        !parsed.isBefore(today)) {
      throw const RegistrationApiException('invalid_birth_date');
    }

    return {
      'firstName': first,
      'lastName': last,
      'nationalId': nationalId,
      'dateOfBirth': dateOfBirth,
    };
  }
}

class RegistrationApiService {
  final http.Client Function() _clientFactory;

  RegistrationApiService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  static Uri buildEndpoint({
    required bool emulator,
    required bool android,
    required String baseUrl,
    required bool completion,
  }) {
    try {
      final session = SessionApiService.buildEndpoint(
        emulator: emulator,
        android: android,
        baseUrl: baseUrl,
      );

      const suffix = '/auth/session';

      if (!session.path.endsWith(suffix)) {
        throw const RegistrationApiException('configuration');
      }

      final prefix = session.path.substring(
        0,
        session.path.length - suffix.length,
      );

      final operation = completion ? 'complete-citizen' : 'verify-citizen';

      return session.replace(path: '$prefix/auth/$operation');
    } on SessionApiException {
      throw const RegistrationApiException('configuration');
    } on FormatException {
      throw const RegistrationApiException('configuration');
    }
  }

  static String normalizePhone(String input) {
    final cleaned = input.trim().replaceAll(RegExp(r'[\s-]'), '');

    if (RegExp(r'^07[789][0-9]{7}$').hasMatch(cleaned)) {
      return '+962${cleaned.substring(1)}';
    }

    if (RegExp(r'^9627[789][0-9]{7}$').hasMatch(cleaned)) {
      return '+$cleaned';
    }

    if (RegExp(r'^009627[789][0-9]{7}$').hasMatch(cleaned)) {
      return '+${cleaned.substring(2)}';
    }

    if (cleaned.startsWith('+962') &&
        !RegExp(r'^[+]9627[789][0-9]{7}$').hasMatch(cleaned)) {
      throw const RegistrationApiException('invalid_phone');
    }

    if (!RegExp(r'^[+][1-9][0-9]{7,14}$').hasMatch(cleaned)) {
      throw const RegistrationApiException('invalid_phone');
    }

    return cleaned;
  }

  Future<void> verifyCitizen({
    required CitizenIdentity identity,
    required bool emulator,
    required bool android,
    required String baseUrl,
  }) async {
    final endpoint = buildEndpoint(
      emulator: emulator,
      android: android,
      baseUrl: baseUrl,
      completion: false,
    );

    final response = await _post(endpoint, identity.toJson());

    if (response['verified'] != true) {
      throw const RegistrationApiException('identity_rejected');
    }
  }

  static bool validRegistrationAuthorization(String value) {
    return RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(value);
  }

  Future<String> authorizeCitizen({
    required CitizenIdentity identity,
    required String phoneNumber,
    required String token,
    String? initialPassword,
    required bool emulator,
    required bool android,
    required String baseUrl,
  }) async {
    if (token.trim().isEmpty || RegExp(r'\s').hasMatch(token)) {
      throw const RegistrationApiException('authentication_required');
    }

    final completion = buildEndpoint(
      emulator: emulator,
      android: android,
      baseUrl: baseUrl,
      completion: true,
    );

    const suffix = '/auth/complete-citizen';

    if (!completion.path.endsWith(suffix)) {
      throw const RegistrationApiException('configuration');
    }

    final prefix = completion.path.substring(
      0,
      completion.path.length - suffix.length,
    );

    final linking = initialPassword != null;
    if (linking &&
        (emulator ||
            baseUrl != CityRuntime.hostedBackendUrl ||
            completion.scheme != 'https' ||
            completion.origin !=
                Uri.parse(CityRuntime.hostedBackendUrl).origin)) {
      throw const RegistrationApiException('configuration');
    }
    final operation = linking ? 'link-citizen' : 'authorize-citizen';
    final endpoint = completion.replace(path: '$prefix/auth/$operation');

    final response = await _post(endpoint, {
      ...identity.toJson(),
      if (initialPassword != null) 'password': initialPassword,
      'phoneNumber': normalizePhone(phoneNumber),
    }, token: token);

    final authorization = response['registrationAuthorization'];
    final expiresIn = response['expiresIn'];

    if (response['authorized'] != true ||
        authorization is! String ||
        !validRegistrationAuthorization(authorization) ||
        expiresIn is! int ||
        expiresIn <= 0 ||
        expiresIn > 300) {
      throw const RegistrationApiException('invalid_authorization_response');
    }

    return authorization;
  }

  Future<void> completeCitizen({
    required CitizenIdentity identity,
    required String phoneNumber,
    required String token,
    required String uid,
    required bool emulator,
    required bool android,
    required String baseUrl,
    String? registrationAuthorization,
  }) async {
    if (token.trim().isEmpty ||
        uid.trim().isEmpty ||
        RegExp(r'\s').hasMatch(token)) {
      throw const RegistrationApiException('authentication_required');
    }

    if (registrationAuthorization != null &&
        !validRegistrationAuthorization(registrationAuthorization)) {
      throw const RegistrationApiException(
        'invalid_registration_authorization',
      );
    }

    final endpoint = buildEndpoint(
      emulator: emulator,
      android: android,
      baseUrl: baseUrl,
      completion: true,
    );

    final response = await _post(
      endpoint,
      {...identity.toJson(), 'phoneNumber': normalizePhone(phoneNumber)},
      token: token,
      registrationAuthorization: registrationAuthorization,
    );

    if (response['success'] != true ||
        response['uid'] != uid ||
        response['role'] != 'citizen') {
      throw const RegistrationApiException('invalid_response');
    }
  }

  Future<Map<String, dynamic>> _post(
    Uri endpoint,
    Map<String, String> body, {
    String? token,
    String? registrationAuthorization,
  }) async {
    final client = _clientFactory();

    try {
      final request = http.Request('POST', endpoint)
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..headers['Accept'] = 'application/json'
        ..headers['Cache-Control'] = 'no-store'
        ..bodyBytes = utf8.encode(jsonEncode(body));

      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }

      if (registrationAuthorization != null) {
        request.headers['X-Registration-Authorization'] =
            registrationAuthorization;
      }

      final streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 90));

      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 90));

      switch (response.statusCode) {
        case 200:
          break;
        case 400:
          throw const RegistrationApiException('identity_rejected');
        case 401:
          throw const RegistrationApiException('authentication_required');
        case 403:
          throw const RegistrationApiException('verification_required');
        case 409:
          throw const RegistrationApiException('registration_conflict');
        case 422:
          throw const RegistrationApiException('invalid_request');
        case 429:
          throw const RegistrationApiException('rate_limited');
        case 503:
          throw const RegistrationApiException('service_unavailable');
        default:
          throw const RegistrationApiException('request_failed');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      if (decoded is! Map<String, dynamic>) {
        throw const RegistrationApiException('invalid_response');
      }

      return decoded;
    } on RegistrationApiException {
      rethrow;
    } on TimeoutException {
      throw const RegistrationApiException('timeout');
    } on FormatException {
      throw const RegistrationApiException('invalid_response');
    } on http.ClientException {
      throw const RegistrationApiException('network_error');
    } finally {
      client.close();
    }
  }
}
