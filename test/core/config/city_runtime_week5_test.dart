import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/core/config/city_runtime.dart';

void main() {
  group('Week 5 application configuration', () {
    test('Production project identity is preserved', () {
      expect(CityRuntime.productionProjectId, 'rasd-5896e');
    });

    test('Testing project is separate', () {
      expect(CityRuntime.emulatorProjectId, 'demo-rasd');
      expect(
        CityRuntime.productionProjectId,
        isNot(CityRuntime.emulatorProjectId),
      );
    });

    test('Project selection matches environment', () {
      expect(
        CityRuntime.expectedProjectId,
        CityRuntime.useEmulators ? 'demo-rasd' : 'rasd-5896e',
      );
    });

    test('Unknown projects cannot perform operations', () {
      expect(CityRuntime.allowsProject('unknown-project'), isFalse);
    });

    test('Direct classification writes require emulators', () {
      expect(
        CityRuntime.classificationWritesEnabled && !CityRuntime.useEmulators,
        isFalse,
      );
    });

    test('Local submission requires emulators', () {
      expect(
        CityRuntime.localSubmissionEnabled && !CityRuntime.useEmulators,
        isFalse,
      );
    });

    test('Empty backend URL rejected', () {
      expect(CityRuntime.isValidBackendUrl(''), isFalse);
    });

    test('HTTP backend rejected', () {
      expect(CityRuntime.isValidBackendUrl('http://example.com'), isFalse);
    });

    test('HTTPS backend accepted', () {
      expect(CityRuntime.isValidBackendUrl('https://example.com'), isTrue);
    });

    test('Embedded credentials rejected', () {
      expect(
        CityRuntime.isValidBackendUrl('https://user:pass@example.com'),
        isFalse,
      );
    });

    test('Backend query parameters rejected', () {
      expect(
        CityRuntime.isValidBackendUrl('https://example.com?key=test'),
        isFalse,
      );
    });

    test('Backend fragments rejected', () {
      expect(
        CityRuntime.isValidBackendUrl('https://example.com#test'),
        isFalse,
      );
    });

    test('Hosted backend requires valid HTTPS', () {
      final url = CityRuntime.hostedBackendUrl;
      expect(url.isEmpty || CityRuntime.isValidBackendUrl(url), isTrue);
    });
  });
}
