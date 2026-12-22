import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:city_issue_reporter/core/services/ai_prediction_service.dart';

class FakeAiClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;

  int requestCount = 0;
  bool closed = false;

  FakeAiClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestCount++;
    return handler(request);
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  late FakeAiClient client;
  late String? currentUid;
  late String? token;
  late String projectId;
  late DateTime now;

  final imageBytes = Uint8List.fromList([
    255,
    216,
    255,
    224,
    10,
    20,
    30,
    255,
    217,
  ]);

  Map<String, dynamic> validResponse() {
    return {
      'success': true,
      'aiPredictedCategory': 'pothole',
      'aiConfidence': 0.95,
      'severity': 'medium',
      'suggestedPriority': 'medium',
      'requiresManualSelection': false,
      'predictionId': 'test-reference',
      'predictionExpiresIn': 600,
    };
  }

  http.StreamedResponse response(
    int status, {
    Object? body,
    Map<String, String>? headers,
  }) {
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          body is String ? body : jsonEncode(body ?? validResponse()),
        ),
      ),
      status,
      headers: headers ?? {'content-type': 'application/json'},
    );
  }

  AiPredictionService buildService({
    bool emulator = true,
    bool android = false,
    Future<String?> Function()? tokenProvider,
  }) {
    return AiPredictionService(
      baseUrl: 'https://example.com',
      useEmulators: emulator,
      isAndroid: android,
      clientFactory: () => client,
      tokenProvider: tokenProvider ?? (() async => token),
      currentUidProvider: () => currentUid,
      projectIdProvider: () => projectId,
      clock: () => now,
    );
  }

  Matcher apiError([int? statusCode]) {
    final matcher = isA<AiPredictionException>();

    if (statusCode == null) {
      return matcher;
    }

    return matcher.having(
      (error) => error.statusCode,
      'statusCode',
      statusCode,
    );
  }

  setUp(() {
    currentUid = 'test-citizen';
    token = 'fake-firebase-token';
    projectId = 'demo-rasd';
    now = DateTime.utc(2026, 12, 22, 12);

    client = FakeAiClient((_) async => response(200));
  });

  group('AI endpoints', () {
    test('Desktop emulator uses localhost', () {
      final service = buildService();

      expect(service.endpoint.toString(), 'http://127.0.0.1:8000/ai/predict');
    });

    test('Android emulator uses host address', () {
      final service = buildService(android: true);

      expect(service.endpoint.toString(), 'http://10.0.2.2:8000/ai/predict');
    });

    test('Hosted backend uses HTTPS', () {
      final service = buildService(emulator: false);

      expect(service.endpoint.toString(), 'https://example.com/ai/predict');
    });

    for (final url in [
      '',
      'http://example.com',
      'https://user@example.com',
      'https://example.com?token=123',
      'https://example.com#fragment',
    ]) {
      test('Rejects invalid hosted URL: $url', () {
        expect(
          () => AiPredictionService.buildEndpoint(
            baseUrl: url,
            emulator: false,
            android: false,
          ),
          throwsA(apiError()),
        );
      });
    }
  });

  group('Successful predictions', () {
    test('Sends authenticated multipart request', () async {
      client = FakeAiClient((request) async {
        expect(request.method, 'POST');

        expect(request.url.path, '/ai/predict');

        expect(request.followRedirects, false);

        expect(request.headers['Authorization'], 'Bearer fake-firebase-token');

        expect(request, isA<http.MultipartRequest>());

        final multipart = request as http.MultipartRequest;

        expect(multipart.fields, isEmpty);
        expect(multipart.files.length, 1);

        final file = multipart.files.single;

        expect(file.field, 'image');
        expect(file.filename, 'report.jpg');

        expect(file.contentType.toString(), 'image/jpeg');

        final uploadedBytes = await file.finalize().toBytes();

        expect(uploadedBytes, orderedEquals(imageBytes));

        return response(200);
      });

      final result = await buildService().predict(
        imageBytes: imageBytes,
        mimeType: 'image/jpeg',
      );

      expect(result.aiPredictedCategory, 'pothole');
      expect(result.aiConfidence, 0.95);
      expect(result.suggestedPriority, 'medium');
      expect(result.predictionId, 'test-reference');
      expect(client.requestCount, 1);
      expect(client.closed, true);
    });

    for (final mimeType in ['image/jpeg', 'image/png', 'image/webp']) {
      test('Accepts MIME type: $mimeType', () async {
        final result = await buildService().predict(
          imageBytes: imageBytes,
          mimeType: mimeType,
        );

        expect(result.aiPredictedCategory, 'pothole');
        expect(client.requestCount, 1);
      });
    }

    test('Handles low confidence', () async {
      client = FakeAiClient(
        (_) async => response(
          200,
          body: {
            ...validResponse(),
            'aiConfidence': 0.40,
            'requiresManualSelection': true,
            'suggestedPriority': null,
          },
        ),
      );

      final result = await buildService().predict(
        imageBytes: imageBytes,
        mimeType: 'image/jpeg',
      );

      expect(result.isLowConfidence, true);
      expect(result.requiresManualSelection, true);
      expect(result.suggestedPriority, isNull);
    });

    test('Handles unknown category', () async {
      client = FakeAiClient(
        (_) async => response(
          200,
          body: {
            ...validResponse(),
            'aiPredictedCategory': null,
            'severity': 'unknown',
            'suggestedPriority': null,
            'requiresManualSelection': true,
          },
        ),
      );

      final result = await buildService().predict(
        imageBytes: imageBytes,
        mimeType: 'image/jpeg',
      );

      expect(result.isUnknownCategory, true);
      expect(result.requiresManualSelection, true);
    });
  });

  group('Image validation', () {
    test('Rejects empty image', () async {
      await expectLater(
        buildService().predict(
          imageBytes: Uint8List(0),
          mimeType: 'image/jpeg',
        ),
        throwsA(apiError()),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects oversized image', () async {
      await expectLater(
        buildService().predict(
          imageBytes: Uint8List(AiPredictionService.maxImageBytes + 1),
          mimeType: 'image/jpeg',
        ),
        throwsA(apiError()),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects unsupported MIME type', () async {
      await expectLater(
        buildService().predict(
          imageBytes: imageBytes,
          mimeType: 'application/pdf',
        ),
        throwsA(apiError()),
      );

      expect(client.requestCount, 0);
    });
  });

  group('Authentication and session protection', () {
    test('Rejects unauthenticated user', () async {
      currentUid = null;

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError(401)),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects missing authentication token', () async {
      token = null;

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError(401)),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects token provider failure', () async {
      final service = buildService(
        tokenProvider: () async {
          throw StateError('Token unavailable');
        },
      );

      await expectLater(
        service.predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError(401)),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects incorrect Firebase project', () async {
      projectId = 'incorrect-project';

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects production project in emulator mode', () async {
      projectId = 'rasd-5896e';

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects account change during token retrieval', () async {
      final service = buildService(
        tokenProvider: () async {
          currentUid = 'different-citizen';
          return token;
        },
      );

      await expectLater(
        service.predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError(401)),
      );

      expect(client.requestCount, 0);
    });

    test('Rejects logout during prediction', () async {
      client = FakeAiClient((_) async {
        currentUid = null;
        return response(200);
      });

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError(401)),
      );

      expect(client.closed, true);
    });

    test('Rejects account change during prediction', () async {
      client = FakeAiClient((_) async {
        currentUid = 'different-citizen';
        return response(200);
      });

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError(401)),
      );
    });
  });

  group('HTTP error handling', () {
    for (final status in [
      302,
      400,
      401,
      403,
      404,
      422,
      429,
      500,
      502,
      503,
      504,
    ]) {
      test('Handles HTTP $status without retrying', () async {
        client = FakeAiClient((_) async => response(status));

        await expectLater(
          buildService().predict(
            imageBytes: imageBytes,
            mimeType: 'image/jpeg',
          ),
          throwsA(apiError(status)),
        );

        expect(client.requestCount, 1);
        expect(client.closed, true);
      });
    }

    test('Reads Retry-After header', () async {
      client = FakeAiClient(
        (_) async => response(429, headers: {'retry-after': '30'}),
      );

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(
          isA<AiPredictionException>().having(
            (error) => error.retryAfterSeconds,
            'retryAfterSeconds',
            30,
          ),
        ),
      );

      expect(client.requestCount, 1);
    });

    test('Ignores invalid Retry-After header', () async {
      client = FakeAiClient(
        (_) async => response(429, headers: {'retry-after': 'invalid'}),
      );

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(
          isA<AiPredictionException>().having(
            (error) => error.retryAfterSeconds,
            'retryAfterSeconds',
            isNull,
          ),
        ),
      );
    });
  });

  group('Network and response errors', () {
    test('Handles network failure', () async {
      client = FakeAiClient((_) async {
        throw http.ClientException('Network unavailable');
      });

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );

      expect(client.requestCount, 1);
      expect(client.closed, true);
    });

    test('Handles timeout exception', () async {
      client = FakeAiClient((_) async {
        throw TimeoutException('Request timeout');
      });

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );

      expect(client.requestCount, 1);
      expect(client.closed, true);
    });

    test('Rejects malformed JSON response', () async {
      client = FakeAiClient((_) async => response(200, body: 'invalid JSON'));

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );
    });

    test('Rejects non-object response', () async {
      client = FakeAiClient((_) async => response(200, body: []));

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );
    });

    test('Rejects invalid prediction data', () async {
      client = FakeAiClient(
        (_) async =>
            response(200, body: {...validResponse(), 'aiConfidence': 5}),
      );

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );
    });

    test('Rejects expired prediction', () async {
      client = FakeAiClient((_) async {
        now = now.add(const Duration(minutes: 11));
        return response(200);
      });

      await expectLater(
        buildService().predict(imageBytes: imageBytes, mimeType: 'image/jpeg'),
        throwsA(apiError()),
      );
    });
  });
}
