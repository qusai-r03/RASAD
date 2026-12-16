import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/core/services/correction_request_api_service.dart';

void main() {
  group('Correction API endpoint', () {
    test('Android emulator submission endpoint', () {
      final uri = CorrectionRequestApiService.buildEndpoint(
        reportId: 'GD-003',
        emulator: true,
        android: true,
        baseUrl: '',
      );

      expect(
        uri.toString(),
        'http://10.0.2.2:8000/reports/GD-003/correction-requests',
      );
    });

    test('Web emulator submission endpoint', () {
      final uri = CorrectionRequestApiService.buildEndpoint(
        reportId: 'GD-003',
        emulator: true,
        android: false,
        baseUrl: '',
      );

      expect(
        uri.toString(),
        'http://127.0.0.1:8000/reports/GD-003/correction-requests',
      );
    });

    test('Android emulator image endpoint', () {
      final uri = CorrectionRequestApiService.buildEndpoint(
        reportId: 'GD-003',
        requestId: 'AbCdEfGhIjKlMnOpQrSt',
        emulator: true,
        android: true,
        baseUrl: '',
      );

      expect(
        uri.toString(),
        'http://10.0.2.2:8000/reports/GD-003/'
        'correction-requests/AbCdEfGhIjKlMnOpQrSt/image',
      );
    });

    test('Production HTTPS endpoint', () {
      final uri = CorrectionRequestApiService.buildEndpoint(
        reportId: 'GD-003',
        emulator: false,
        android: false,
        baseUrl: 'https://api.example.com',
      );

      expect(
        uri.toString(),
        'https://api.example.com/reports/GD-003/correction-requests',
      );
    });

    test('Production endpoint preserves path prefix', () {
      final uri = CorrectionRequestApiService.buildEndpoint(
        reportId: 'GD-003',
        emulator: false,
        android: false,
        baseUrl: 'https://api.example.com/v1/',
      );

      expect(
        uri.toString(),
        'https://api.example.com/v1/reports/GD-003/correction-requests',
      );
    });

    test('Production HTTP is rejected', () {
      expect(
        () => CorrectionRequestApiService.buildEndpoint(
          reportId: 'GD-003',
          emulator: false,
          android: false,
          baseUrl: 'http://api.example.com',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Empty production URL is rejected', () {
      expect(
        () => CorrectionRequestApiService.buildEndpoint(
          reportId: 'GD-003',
          emulator: false,
          android: false,
          baseUrl: '',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Invalid report ID is rejected', () {
      expect(
        () => CorrectionRequestApiService.buildEndpoint(
          reportId: '../invalid',
          emulator: true,
          android: true,
          baseUrl: '',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Invalid request ID is rejected', () {
      expect(
        () => CorrectionRequestApiService.buildEndpoint(
          reportId: 'GD-003',
          requestId: '../invalid',
          emulator: true,
          android: true,
          baseUrl: '',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('URL containing query parameters is rejected', () {
      expect(
        () => CorrectionRequestApiService.buildEndpoint(
          reportId: 'GD-003',
          emulator: false,
          android: false,
          baseUrl: 'https://api.example.com?token=test',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('URL containing credentials is rejected', () {
      expect(
        () => CorrectionRequestApiService.buildEndpoint(
          reportId: 'GD-003',
          emulator: false,
          android: false,
          baseUrl: 'https://user:password@api.example.com',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });
  });

  group('Correction image validation', () {
    test('JPEG signature is detected', () {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);

      expect(
        CorrectionRequestApiService.detectImageMimeType(bytes),
        'image/jpeg',
      );
    });

    test('PNG signature is detected', () {
      final bytes = Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ]);

      expect(
        CorrectionRequestApiService.detectImageMimeType(bytes),
        'image/png',
      );
    });

    test('WebP signature is detected', () {
      final bytes = Uint8List.fromList([
        0x52,
        0x49,
        0x46,
        0x46,
        0x00,
        0x00,
        0x00,
        0x00,
        0x57,
        0x45,
        0x42,
        0x50,
      ]);

      expect(
        CorrectionRequestApiService.detectImageMimeType(bytes),
        'image/webp',
      );
    });

    test('Empty image is rejected', () {
      expect(
        () => CorrectionRequestApiService.detectImageMimeType(Uint8List(0)),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Unsupported image signature is rejected', () {
      final bytes = Uint8List.fromList([0x47, 0x49, 0x46, 0x38]);

      expect(
        () => CorrectionRequestApiService.detectImageMimeType(bytes),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Incomplete JPEG signature is rejected', () {
      final bytes = Uint8List.fromList([0xFF, 0xD8]);

      expect(
        () => CorrectionRequestApiService.detectImageMimeType(bytes),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Image larger than 5 MiB is rejected', () {
      final bytes = Uint8List(CorrectionRequestApiService.maxImageBytes + 1);

      bytes[0] = 0xFF;
      bytes[1] = 0xD8;
      bytes[2] = 0xFF;

      expect(
        () => CorrectionRequestApiService.detectImageMimeType(bytes),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Image signature at exactly 5 MiB is accepted', () {
      final bytes = Uint8List(CorrectionRequestApiService.maxImageBytes);

      bytes[0] = 0xFF;
      bytes[1] = 0xD8;
      bytes[2] = 0xFF;

      expect(
        CorrectionRequestApiService.detectImageMimeType(bytes),
        'image/jpeg',
      );
    });
  });

  group('Correction image URL expiration', () {
    test('Valid image URL is not expired', () {
      final result = CorrectionImageResult(
        imageUrl: Uri.parse('https://example.com/image'),
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      );

      expect(result.isExpired, isFalse);
    });

    test('Old image URL is expired', () {
      final result = CorrectionImageResult(
        imageUrl: Uri.parse('https://example.com/image'),
        expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );

      expect(result.isExpired, isTrue);
    });

    test('Current expiration time is considered expired', () {
      final result = CorrectionImageResult(
        imageUrl: Uri.parse('https://example.com/image'),
        expiresAt: DateTime.now(),
      );

      expect(result.isExpired, isTrue);
    });
  });

  group('Correction submission result', () {
    test('Submission result supports image attachment', () {
      const result = CorrectionSubmissionResult(
        reportId: 'GD-003',
        requestId: 'AbCdEfGhIjKlMnOpQrSt',
        hasImage: true,
      );

      expect(result.reportId, 'GD-003');
      expect(result.requestId, 'AbCdEfGhIjKlMnOpQrSt');
      expect(result.hasImage, isTrue);
    });

    test('Submission result supports text-only request', () {
      const result = CorrectionSubmissionResult(
        reportId: 'GD-003',
        requestId: 'AbCdEfGhIjKlMnOpQrSt',
        hasImage: false,
      );

      expect(result.hasImage, isFalse);
    });

    test('API exception retains status code', () {
      const error = CorrectionApiException('Access denied', statusCode: 403);

      expect(error.statusCode, 403);
      expect(error.toString(), 'Access denied');
    });
  });

  group('Correction request input validation', () {
    test('Invalid correction reason type is rejected', () async {
      final service = CorrectionRequestApiService();

      await expectLater(
        service.submitCorrectionRequest(
          reportId: 'GD-003',
          reasonType: 'invalid_type',
          reason: 'Test correction',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Empty correction explanation is rejected', () async {
      final service = CorrectionRequestApiService();

      await expectLater(
        service.submitCorrectionRequest(
          reportId: 'GD-003',
          reasonType: 'incorrect_status',
          reason: '',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Whitespace-only explanation is rejected', () async {
      final service = CorrectionRequestApiService();

      await expectLater(
        service.submitCorrectionRequest(
          reportId: 'GD-003',
          reasonType: 'incorrect_status',
          reason: '    ',
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Explanation exceeding 500 characters is rejected', () async {
      final service = CorrectionRequestApiService();

      await expectLater(
        service.submitCorrectionRequest(
          reportId: 'GD-003',
          reasonType: 'incorrect_status',
          reason: List.filled(501, 'a').join(),
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });

    test('Invalid image is rejected before authentication', () async {
      final service = CorrectionRequestApiService();

      await expectLater(
        service.submitCorrectionRequest(
          reportId: 'GD-003',
          reasonType: 'incorrect_status',
          reason: 'Test correction',
          imageBytes: Uint8List.fromList([1, 2, 3]),
        ),
        throwsA(isA<CorrectionApiException>()),
      );
    });
  });
}
