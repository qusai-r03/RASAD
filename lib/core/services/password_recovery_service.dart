import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import '../config/city_runtime.dart';
import 'registration_api_service.dart';
import 'registration_otp_service.dart';

/// A short-lived exchange. Never signs the default Firebase app in or stores a refresh token.
class PasswordRecoveryService {
  final RegistrationOtpGateway gateway;
  final http.Client _client;
  final String _apiKey;
  String? _challenge, _token, _uid, _phone;
  int? _resend;
  DateTime? _sent;
  bool _closed = false, _busy = false;

  PasswordRecoveryService(this.gateway, this._client, this._apiKey);

  factory PasswordRecoveryService.hosted() {
    final config = Firebase.app().options;
    if (!CityRuntime.hostedBackendConfigured ||
        config.projectId != CityRuntime.productionProjectId) {
      throw StateError('Recovery unavailable');
    }
    return PasswordRecoveryService(
      FirebaseRegistrationOtpGateway(),
      http.Client(),
      config.apiKey,
    );
  }

  void dispose() {
    _closed = true;
    _token = _challenge = _phone = _uid = null;
    _client.close();
  }

  void _check(bool valid) {
    if (_closed || !valid) throw StateError('Recovery unavailable');
  }

  Future<bool> send(String number) async {
    if (_closed ||
        _busy ||
        _token != null ||
        (_sent != null && DateTime.now().difference(_sent!).inSeconds < 60)) {
      return false;
    }
    _busy = true;
    try {
      final phone = RegistrationApiService.normalizePhone(number);
      _check(phone.startsWith('+962') && (_phone == null || _phone == phone));
      final result = Completer<bool>();
      void finish(String? id, int? resend) {
        if (result.isCompleted || _closed) return;
        if (id == null || id.isEmpty) {
          result.complete(false);
          return;
        }
        _phone = phone;
        _resend = resend;
        _challenge = id;
        _sent = DateTime.now();
        result.complete(true);
      }

      unawaited(
        gateway
            .send(
              phoneNumber: phone,
              resendToken: _resend,
              onCodeSent: finish,
              onFailure: (_) => finish(null, null),
              // Instant credentials alone cannot prove a manually entered SMS code.
              onAutomatic: (_) => finish(null, null),
              onTimeout: (_) => finish(null, null),
            )
            .catchError((Object _) => finish(null, null)),
      );
      return await result.future.timeout(
        const Duration(seconds: 75),
        onTimeout: () {
          finish(null, null);
          return false;
        },
      );
    } finally {
      _busy = false;
    }
  }

  Future<http.Response> _post(http.Request request) async {
    _check(true);
    request.followRedirects = false;
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 95));
  }

  Future<Map<String, dynamic>> _firebase(
    String method,
    Map<String, String> body,
  ) async {
    final uri = Uri.https(
      'identitytoolkit.googleapis.com',
      '/v1/accounts:$method',
      {'key': _apiKey},
    );
    final response = await _post(
      http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body),
    );
    _check(response.statusCode == 200);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> _authorize(String token) async {
    final uri = Uri.parse(CityRuntime.hostedBackendUrl)
        .resolve('/auth/recovery-session');
    final response = await _post(
      http.Request('POST', uri)..headers['Authorization'] = 'Bearer $token',
    );
    _check(response.statusCode == 204);
  }

  Future<void> verify(String code) async {
    _check(
      !_busy && _challenge != null && RegExp(r'^[0-9]{6}$').hasMatch(code),
    );
    _busy = true;
    try {
      final data = await _firebase('signInWithPhoneNumber', {
        'operation': 'REAUTH',
        'sessionInfo': _challenge!,
        'code': code,
      });
      final token = data['idToken'] as String;
      final uid = data['localId'] as String;
      _check(
        data['isNewUser'] != true &&
            data['phoneNumber'] == _phone &&
            uid.isNotEmpty &&
            token.isNotEmpty,
      );
      await _authorize(token);
      _challenge = null;
      _token = token;
      _uid = uid;
    } finally {
      _busy = false;
    }
  }

  Future<void> reset(String password) async {
    _check(!_busy && _token != null && password.length >= 8);
    _busy = true;
    try {
      final token = _token!;
      await _authorize(token);
      final result = await _firebase('update', {
        'idToken': token,
        'password': password,
      });
      _check(result['localId'] == _uid);
      _token = null;
    } finally {
      _busy = false;
    }
  }
}
