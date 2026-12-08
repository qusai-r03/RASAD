import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:city_issue_reporter/core/services/local_report_submission_service.dart';

void main() {
  test('Submission sends bearer and multipart fields to local endpoint', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), localReportEndpoint);
      expect(request.method, 'POST');
      expect(request.headers['authorization'], 'Bearer demo-token');
      expect(request.headers['content-type'], contains('multipart/form-data'));
      expect(request.body, contains('pothole'));
      expect(request.body, contains('31.95'));
      expect(request.body, contains('demo.png'));
      return http.Response('{"success":true,"reportId":"abc123"}', 200);
    });
    final result = await LocalReportSubmissionService(client).submit(
      token: 'demo-token', category: 'pothole', description: 'test',
      latitude: 31.95, longitude: 35.91, image: Uint8List.fromList([1,2,3]));
    expect(result, 'abc123');
  });

  test('Unsupported city response is not treated as success', () async {
    final client = MockClient((_) async => http.Response('{}', 422));
    await expectLater(LocalReportSubmissionService(client).submit(
      token: 'demo-token', category: 'pothole', description: '',
      latitude: 0, longitude: 0, image: Uint8List.fromList([1])),
      throwsA(isA<StateError>()));
  });
}
