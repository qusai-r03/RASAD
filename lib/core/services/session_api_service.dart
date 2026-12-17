import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class SessionApiException implements Exception {
  final String code;

  const SessionApiException(this.code);

  @override
  String toString() => 'SessionApiException($code)';
}

class VerifiedSession {
  final String uid;
  final String role;

  const VerifiedSession({required this.uid, required this.role});
}

class SessionApiService {
  final http.Client Function() _clientFactory;

  SessionApiService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? (() => http.Client());

  static Uri buildEndpoint({
    required bool emulator,
    required bool android,
    required String baseUrl,
  }) {
    if (emulator) {
      return Uri.parse(
        android
            ? 'http://10.0.2.2:8000/auth/session'
            : 'http://127.0.0.1:8000/auth/session',
      );
    }

    final uri = Uri.tryParse(baseUrl);

    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const SessionApiException('invalid_backend_url');
    }

    final path = uri.path.replaceAll(RegExp(r'/+$'), '');

    return uri.replace(path: '$path/auth/session');
  }

  static VerifiedSession parseResponse(
    http.Response response,
    String expectedUid,
  ) {
    if (response.statusCode == 401) {
      throw const SessionApiException('unauthorized');
    }

    if (response.statusCode == 403) {
      throw const SessionApiException('access_denied');
    }

    if (response.statusCode != 200) {
      throw const SessionApiException('service_unavailable');
    }

    Object? data;

    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const SessionApiException('invalid_response');
    }

    if (data is! Map<String, dynamic> ||
        data['success'] != true ||
        expectedUid.isEmpty ||
        data['uid'] != expectedUid) {
      throw const SessionApiException('invalid_session');
    }

    final role = data['role'];

    if (role != 'citizen' && role != 'employee') {
      throw const SessionApiException('invalid_role');
    }

    return VerifiedSession(uid: expectedUid, role: role as String);
  }

  Future<VerifiedSession> verify({
    required String token,
    required String uid,
    required bool emulator,
    required bool android,
    required String baseUrl,
  }) async {
    if (token.trim().isEmpty || uid.trim().isEmpty) {
      throw const SessionApiException('missing_credentials');
    }

    final endpoint = buildEndpoint(
      emulator: emulator,
      android: android,
      baseUrl: baseUrl,
    );

    final request = http.Request('GET', endpoint)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';

    final client = _clientFactory();

    try {
      final streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 15));

      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 15));

      return parseResponse(response, uid);
    } on TimeoutException {
      throw const SessionApiException('timeout');
    } on http.ClientException {
      throw const SessionApiException('network_error');
    } finally {
      client.close();
    }
  }
}
