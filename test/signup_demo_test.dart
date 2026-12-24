import 'package:city_issue_reporter/features/authentication/screens/signup_screen.dart';
import 'package:city_issue_reporter/core/config/city_runtime.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Signup rejects an unrelated Firebase project', () {
    expect(signupAllowed('other-project'), isFalse);
  });

  test('Hosted signup defaults on for Android debug with the RASD server', () {
    if (CityRuntime.useEmulators) return;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      expect(signupAllowed('demo-rasd'), isFalse);
      expect(
        signupAllowed('rasd-5896e'),
        kDebugMode &&
            !kIsWeb &&
            const bool.fromEnvironment(
              'RASD_DEMO_SIGNUP',
              defaultValue: true,
            ) &&
            CityRuntime.operations &&
            CityRuntime.apiBaseUrl == CityRuntime.hostedBackendUrl,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(signupAllowed('rasd-5896e'), isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
