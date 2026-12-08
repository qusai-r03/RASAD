import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/core/services/report_submission_service.dart';

void main() {
  test('Arabic labels map to canonical categories', () {
    expect(canonicalSubmissionCategory('حفرة في الطريق'), 'pothole');
    expect(canonicalSubmissionCategory('نفايات متراكمة'), 'garbage');
    expect(canonicalSubmissionCategory('إنارة شوارع'), 'street_light');
    expect(canonicalSubmissionCategory('تسرب مياه'), 'water_leak');
    expect(() => canonicalSubmissionCategory('other'), throwsFormatException);
  });
  test('Emulator cannot send to a remote backend', () {
    expect(submissionEndpoint(emulator: true, baseUrl: 'https://example.com').toString(),
        'http://127.0.0.1:8000/reports/');
  });
  test('Production requires explicit HTTPS backend', () {
    expect(() => submissionEndpoint(emulator: false, baseUrl: ''), throwsFormatException);
    expect(() => submissionEndpoint(emulator: false, baseUrl: 'http://example.com'), throwsFormatException);
    expect(submissionEndpoint(emulator: false, baseUrl: 'https://example.com/').toString(),
        'https://example.com/reports/');
  });
}
