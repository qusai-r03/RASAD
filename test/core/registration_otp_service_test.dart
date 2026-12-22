import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/core/services/registration_otp_service.dart';

class FakeOtpGateway implements RegistrationOtpGateway {
  String? phone;
  int? token;
  int sends = 0;

  String? receivedCode;
  String? receivedId;

  late void Function(PhoneAuthCredential) automatic;
  late void Function(String) failure;
  late void Function(String, int?) sent;
  late void Function(String) timeout;

  @override
  Future<void> send({
    required String phoneNumber,
    required int? resendToken,
    required void Function(PhoneAuthCredential) onAutomatic,
    required void Function(String) onFailure,
    required void Function(String, int?) onCodeSent,
    required void Function(String) onTimeout,
  }) async {
    phone = phoneNumber;
    token = resendToken;
    sends++;

    automatic = onAutomatic;
    failure = onFailure;
    sent = onCodeSent;
    timeout = onTimeout;
  }

  @override
  PhoneAuthCredential credential({
    required String verificationId,
    required String smsCode,
  }) {
    receivedCode = smsCode;
    receivedId = verificationId;

    return PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
  }
}

void main() {
  late FakeOtpGateway gateway;
  late RegistrationOtpService service;
  late DateTime clock;

  late int sentCount;
  late int automaticCount;
  late int timeoutCount;
  String? failure;

  setUp(() {
    gateway = FakeOtpGateway();
    clock = DateTime(2026, 1, 1);

    service = RegistrationOtpService(gateway: gateway, clock: () => clock);

    sentCount = 0;
    automaticCount = 0;
    timeoutCount = 0;
    failure = null;
  });

  Future<void> send([String phone = '0790000000']) {
    return service.send(
      phoneNumber: phone,
      onCodeSent: () => sentCount++,
      onAutomatic: (_) => automaticCount++,
      onFailure: (error) => failure = error,
      onAutoRetrievalTimeout: () => timeoutCount++,
    );
  }

  Future<void> resend() {
    return service.resend(
      onCodeSent: () => sentCount++,
      onAutomatic: (_) => automaticCount++,
      onFailure: (error) => failure = error,
    );
  }

  Matcher otpError(String code) {
    return isA<RegistrationOtpException>().having(
      (error) => error.code,
      'code',
      code,
    );
  }

  group('OTP validation', () {
    test('Six digits accepted', () {
      expect(RegistrationOtpService.validateCode('123456'), '123456');
    });

    test('Leading zero preserved', () {
      expect(RegistrationOtpService.validateCode('012345'), '012345');
    });

    test('Whitespace trimmed', () {
      expect(RegistrationOtpService.validateCode(' 123456 '), '123456');
    });

    for (final value in [
      '',
      '12345',
      '1234567',
      'ABCDEF',
      '12345A',
      '12 345',
    ]) {
      test('Reject invalid code $value', () {
        expect(
          () => RegistrationOtpService.validateCode(value),
          throwsA(otpError('invalid_code')),
        );
      });
    }
  });

  group('OTP lifecycle', () {
    test('Initial state', () {
      expect(service.isSending, isFalse);
      expect(service.hasChallenge, isFalse);
      expect(service.canResend, isFalse);
      expect(service.remainingSeconds, 0);
    });

    test('Jordanian phone normalized', () async {
      await send();
      expect(gateway.phone, '+962790000000');
      expect(service.phoneNumber, '+962790000000');
    });

    test('Invalid phone rejected before Firebase', () async {
      await expectLater(send('invalid'), throwsA(otpError('invalid_phone')));

      expect(gateway.sends, 0);
    });

    test('First request has no resend token', () async {
      await send();
      expect(gateway.token, isNull);
    });

    test('Sending state preserved until callback', () async {
      await send();
      expect(service.isSending, isTrue);

      gateway.sent('verification-1', 10);

      expect(service.isSending, isFalse);
      expect(service.hasChallenge, isTrue);
      expect(sentCount, 1);
    });

    test('Duplicate requests blocked', () async {
      await send();

      await expectLater(send(), throwsA(otpError('request_in_progress')));

      expect(gateway.sends, 1);
    });

    test('Cooldown starts at sixty seconds', () async {
      await send();
      gateway.sent('verification-1', 10);

      expect(service.remainingSeconds, 60);
      expect(service.canResend, isFalse);
    });

    test('Cooldown decreases', () async {
      await send();
      gateway.sent('verification-1', 10);

      clock = clock.add(const Duration(seconds: 25));

      expect(service.remainingSeconds, 35);
    });

    test('Early resend rejected', () async {
      await send();
      gateway.sent('verification-1', 10);

      await expectLater(resend(), throwsA(otpError('resend_cooldown')));

      expect(gateway.sends, 1);
    });

    test('Resend available after sixty seconds', () async {
      await send();
      gateway.sent('verification-1', 10);

      clock = clock.add(const Duration(seconds: 60));

      expect(service.canResend, isTrue);

      await resend();

      expect(gateway.sends, 2);
      expect(gateway.token, 10);
    });

    test('New phone never reuses old resend token', () async {
      await send();
      gateway.sent('verification-1', 10);

      await send('0780000000');

      expect(gateway.token, isNull);
      expect(service.hasChallenge, isFalse);
    });

    test('Manual verification needs a challenge', () {
      expect(
        () => service.manualCredential('123456'),
        throwsA(otpError('missing_challenge')),
      );
    });

    test('Manual credential uses correct challenge', () async {
      await send();
      gateway.sent('verification-1', 10);

      service.manualCredential('123456');

      expect(gateway.receivedId, 'verification-1');
      expect(gateway.receivedCode, '123456');
    });

    test('Manual verification rejects malformed code', () async {
      await send();
      gateway.sent('verification-1', 10);

      expect(
        () => service.manualCredential('abc'),
        throwsA(otpError('invalid_code')),
      );

      expect(gateway.receivedCode, isNull);
    });

    test('Resend replaces verification ID', () async {
      await send();
      gateway.sent('verification-1', 10);

      clock = clock.add(const Duration(seconds: 61));

      await resend();
      gateway.sent('verification-2', 11);

      service.manualCredential('654321');

      expect(gateway.receivedId, 'verification-2');
    });

    test('Stale callback ignored', () async {
      await send();
      final oldCallback = gateway.sent;

      gateway.sent('verification-1', 10);

      await send('0780000000');

      oldCallback('stale-verification', 12);

      expect(service.hasChallenge, isFalse);
      expect(sentCount, 1);
    });

    test('Automatic verification callback delivered', () async {
      await send();

      final credential = PhoneAuthProvider.credential(
        verificationId: 'automatic',
        smsCode: '123456',
      );

      gateway.automatic(credential);

      expect(automaticCount, 1);
      expect(service.isSending, isFalse);
    });

    test('Duplicate automatic callback ignored', () async {
      await send();

      final credential = PhoneAuthProvider.credential(
        verificationId: 'automatic',
        smsCode: '123456',
      );

      gateway.automatic(credential);
      gateway.automatic(credential);

      expect(automaticCount, 1);
    });

    test('Auto retrieval timeout preserves manual entry', () async {
      await send();
      gateway.sent('verification-1', 10);
      gateway.timeout('verification-1');

      expect(timeoutCount, 1);
      expect(service.hasChallenge, isTrue);
      expect(service.isSending, isFalse);
    });

    test('Failure releases sending state', () async {
      await send();

      gateway.failure('too-many-requests');

      expect(failure, 'rate_limited');
      expect(service.isSending, isFalse);
    });

    test('Reset clears sensitive challenge state', () async {
      await send();
      gateway.sent('verification-1', 10);

      service.reset();

      expect(service.hasChallenge, isFalse);
      expect(service.phoneNumber, isNull);
      expect(service.remainingSeconds, 0);
    });

    test('Disposed service ignores callbacks', () async {
      await send();

      service.dispose();
      gateway.sent('verification-1', 10);

      expect(sentCount, 0);
      expect(service.hasChallenge, isFalse);
    });

    test('Disposed service rejects new requests', () async {
      service.dispose();

      await expectLater(send(), throwsA(otpError('disposed')));
    });
  });

  group('Firebase error handling', () {
    const errors = {
      'invalid-phone-number': 'invalid_phone',
      'invalid-verification-code': 'incorrect_code',
      'session-expired': 'expired_code',
      'invalid-verification-id': 'expired_code',
      'too-many-requests': 'rate_limited',
      'quota-exceeded': 'quota_exceeded',
      'network-request-failed': 'network_error',
      'credential-already-in-use': 'phone_in_use',
      'operation-not-allowed': 'phone_auth_disabled',
      'app-not-authorized': 'app_configuration',
      'invalid-app-credential': 'app_configuration',
      'unknown-error': 'verification_failed',
    };

    for (final entry in errors.entries) {
      test('Map ${entry.key}', () {
        expect(RegistrationOtpService.mapError(entry.key), entry.value);
      });
    }
  });
}
