import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/core/services/report_submission_service.dart';

void main() {
  test('Arabic labels map to canonical categories', () {
    expect(canonicalSubmissionCategory('حفرة في الطريق'), 'pothole');
    expect(canonicalSubmissionCategory('نفايات متراكمة'), 'garbage');
    expect(canonicalSubmissionCategory('الأرصفة المتضررة'), 'damaged_sidewalk');
    expect(canonicalSubmissionCategory('الكلاب الضالة'), 'stray_dogs');
    expect(() => canonicalSubmissionCategory('street_light'), throwsFormatException);
    expect(() => canonicalSubmissionCategory('تسرب مياه'), throwsFormatException);
    expect(() => canonicalSubmissionCategory('other'), throwsFormatException);
  });
  test('Emulator cannot send to a remote backend', () {
    expect(submissionEndpoint(emulator: true, baseUrl: 'https://example.com').toString(),
        'http://127.0.0.1:8000/reports/');
  });
  test('Android emulator shares the same backend as AI prediction', () {
    expect(submissionEndpoint(emulator: true, baseUrl: '', android: true).toString(),
        'http://10.0.2.2:8000/reports/');
  });
  test('Production requires explicit HTTPS backend', () {
    expect(() => submissionEndpoint(emulator: false, baseUrl: ''), throwsFormatException);
    expect(() => submissionEndpoint(emulator: false, baseUrl: 'http://example.com'), throwsFormatException);
    expect(submissionEndpoint(emulator: false, baseUrl: 'https://example.com/').toString(),
        'https://example.com/reports/');
  });
}
