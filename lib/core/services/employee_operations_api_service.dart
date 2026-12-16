import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/city_runtime.dart';

const employeeOperationsApiEnabled =
    CityRuntime.operations &&
    bool.fromEnvironment('ENABLE_EMPLOYEE_OPERATIONS_API');

class EmployeeOperationsApiException implements Exception {
  final String message;
  final int? statusCode;

  const EmployeeOperationsApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class EmployeeOperationsApiService {
  final FirebaseApp app;

  EmployeeOperationsApiService({required this.app});

  static Uri buildEndpoint({
    required bool emulator,
    required bool android,
    required String baseUrl,
    required String reportId,
    required List<String> operation,
  }) {
    final validId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

    if (!validId.hasMatch(reportId) ||
        operation.isEmpty ||
        operation.any((part) => !validId.hasMatch(part))) {
      throw const EmployeeOperationsApiException(
        'Invalid operation or report ID.',
      );
    }

    final base = emulator
        ? Uri.parse(android ? 'http://10.0.2.2:8000' : 'http://127.0.0.1:8000')
        : Uri.tryParse(baseUrl);

    if (base == null ||
        base.host.isEmpty ||
        (!emulator && base.scheme != 'https') ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment) {
      throw const EmployeeOperationsApiException('Invalid backend URL.');
    }

    final prefix = base.path.replaceAll(RegExp(r'/+$'), '');

    return base.replace(
      path: '$prefix/reports/$reportId/${operation.join('/')}',
    );
  }

  Future<Map<String, dynamic>> execute({
    required String reportId,
    required List<String> operation,
    required String method,
    Map<String, dynamic>? body,
  }) async {
    if (!employeeOperationsApiEnabled ||
        !CityRuntime.allowsProject(app.options.projectId)) {
      throw const EmployeeOperationsApiException(
        'Employee backend operations are disabled.',
      );
    }

    if (!{'POST', 'PATCH'}.contains(method)) {
      throw ArgumentError('Unsupported HTTP method.');
    }

    final auth = FirebaseAuth.instanceFor(app: app);
    final user = auth.currentUser;

    if (user == null) {
      throw const EmployeeOperationsApiException('Please sign in again.');
    }

    final token = await user.getIdToken();

    if (token == null || token.isEmpty || auth.currentUser?.uid != user.uid) {
      throw const EmployeeOperationsApiException(
        'Invalid authentication session.',
      );
    }

    final uri = buildEndpoint(
      emulator: CityRuntime.useEmulators,
      android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
      baseUrl: const String.fromEnvironment('RASD_API_URL'),
      reportId: reportId,
      operation: operation,
    );

    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';

    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final client = http.Client();

    try {
      final streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 60));

      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 60));

      if (auth.currentUser?.uid != user.uid) {
        throw const EmployeeOperationsApiException(
          'Authentication session changed.',
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = switch (response.statusCode) {
          401 => 'Please sign in again.',
          403 => 'You are not authorized for this operation.',
          404 => 'Report or correction request not found.',
          409 => 'The report changed or the operation is not allowed.',
          422 => 'Invalid operation data.',
          503 => 'Backend service temporarily unavailable.',
          _ => 'Unable to complete the operation.',
        };

        throw EmployeeOperationsApiException(
          message,
          statusCode: response.statusCode,
        );
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (data is! Map<String, dynamic> ||
          data['success'] != true ||
          data['reportId'] != reportId) {
        throw const EmployeeOperationsApiException(
          'Unable to confirm the operation. Refresh the report.',
        );
      }

      return data;
    } finally {
      client.close();
    }
  }
}
