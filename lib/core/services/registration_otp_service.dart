import 'package:firebase_auth/firebase_auth.dart';

import 'registration_api_service.dart';

class RegistrationOtpException implements Exception {
  final String code;

  const RegistrationOtpException(this.code);

  @override
  String toString() => 'RegistrationOtpException($code)';
}

abstract class RegistrationOtpGateway {
  Future<void> send({
    required String phoneNumber,
    required int? resendToken,
    required void Function(PhoneAuthCredential) onAutomatic,
    required void Function(String) onFailure,
    required void Function(String, int?) onCodeSent,
    required void Function(String) onTimeout,
  });

  PhoneAuthCredential credential({
    required String verificationId,
    required String smsCode,
  });
}

class FirebaseRegistrationOtpGateway implements RegistrationOtpGateway {
  final FirebaseAuth _auth;

  FirebaseRegistrationOtpGateway({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance;

  @override
  Future<void> send({
    required String phoneNumber,
    required int? resendToken,
    required void Function(PhoneAuthCredential) onAutomatic,
    required void Function(String) onFailure,
    required void Function(String, int?) onCodeSent,
    required void Function(String) onTimeout,
  }) {
    return _auth.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      timeout: const Duration(seconds: 60),
      forceResendingToken: resendToken,
      verificationCompleted: onAutomatic,
      verificationFailed: (error) => onFailure(error.code),
      codeSent: onCodeSent,
      codeAutoRetrievalTimeout: onTimeout,
    );
  }

  @override
  PhoneAuthCredential credential({
    required String verificationId,
    required String smsCode,
  }) {
    return PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
  }
}

class RegistrationOtpService {
  final RegistrationOtpGateway _gateway;
  final DateTime Function() _clock;

  static const cooldown = Duration(seconds: 60);

  String? _phone;
  String? _verificationId;
  int? _resendToken;
  DateTime? _sentAt;
  bool _sending = false;
  bool _closed = false;
  int _generation = 0;

  RegistrationOtpService({
    RegistrationOtpGateway? gateway,
    DateTime Function()? clock,
  }) : _gateway = gateway ?? FirebaseRegistrationOtpGateway(),
       _clock = clock ?? DateTime.now;

  bool get isSending => _sending;

  bool get hasChallenge => !_closed && _verificationId != null;

  String? get phoneNumber => _phone;

  int get remainingSeconds {
    final sentAt = _sentAt;

    if (sentAt == null) {
      return 0;
    }

    final elapsed = _clock().difference(sentAt).inSeconds;

    return (cooldown.inSeconds - elapsed).clamp(0, cooldown.inSeconds).toInt();
  }

  bool get canResend =>
      !_closed && !_sending && _phone != null && remainingSeconds == 0;

  static String validateCode(String input) {
    final code = input.trim();

    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      throw const RegistrationOtpException('invalid_code');
    }

    return code;
  }

  static String mapError(String code) {
    switch (code) {
      case 'invalid-phone-number':
        return 'invalid_phone';
      case 'invalid-verification-code':
        return 'incorrect_code';
      case 'session-expired':
      case 'invalid-verification-id':
        return 'expired_code';
      case 'too-many-requests':
        return 'rate_limited';
      case 'quota-exceeded':
        return 'quota_exceeded';
      case 'network-request-failed':
        return 'network_error';
      case 'credential-already-in-use':
        return 'phone_in_use';
      case 'operation-not-allowed':
        return 'phone_auth_disabled';
      case 'app-not-authorized':
      case 'invalid-app-credential':
        return 'app_configuration';
      default:
        return 'verification_failed';
    }
  }

  Future<void> send({
    required String phoneNumber,
    required void Function() onCodeSent,
    required void Function(PhoneAuthCredential) onAutomatic,
    required void Function(String) onFailure,
    void Function()? onAutoRetrievalTimeout,
  }) async {
    if (_closed) {
      throw const RegistrationOtpException('disposed');
    }

    if (_sending) {
      throw const RegistrationOtpException('request_in_progress');
    }

    String normalized;

    try {
      normalized = RegistrationApiService.normalizePhone(phoneNumber);
    } on RegistrationApiException {
      throw const RegistrationOtpException('invalid_phone');
    }

    if (_phone == normalized && remainingSeconds > 0) {
      throw const RegistrationOtpException('resend_cooldown');
    }

    final samePhone = _phone == normalized;
    final token = samePhone ? _resendToken : null;

    if (!samePhone) {
      _verificationId = null;
      _resendToken = null;
      _sentAt = null;
    }

    _phone = normalized;
    _sending = true;

    final generation = ++_generation;

    bool current() => !_closed && generation == _generation;

    void fail(String code) {
      if (!current()) {
        return;
      }

      _sending = false;
      _generation++;
      onFailure(mapError(code));
    }

    try {
      await _gateway.send(
        phoneNumber: normalized,
        resendToken: token,
        onAutomatic: (credential) {
          if (!current()) {
            return;
          }

          _sending = false;
          _generation++;
          onAutomatic(credential);
        },
        onFailure: fail,
        onCodeSent: (verificationId, resendToken) {
          if (!current()) {
            return;
          }

          if (verificationId.trim().isEmpty) {
            fail('invalid-verification-id');
            return;
          }

          _verificationId = verificationId;
          _resendToken = resendToken;
          _sentAt = _clock();
          _sending = false;

          onCodeSent();
        },
        onTimeout: (verificationId) {
          if (!current()) {
            return;
          }

          _sending = false;

          if (verificationId.trim().isNotEmpty) {
            _verificationId = verificationId;
          }

          onAutoRetrievalTimeout?.call();
        },
      );
    } on FirebaseAuthException catch (error) {
      fail(error.code);
    } catch (_) {
      fail('verification-failed');
    }
  }

  Future<void> resend({
    required void Function() onCodeSent,
    required void Function(PhoneAuthCredential) onAutomatic,
    required void Function(String) onFailure,
    void Function()? onAutoRetrievalTimeout,
  }) {
    final phone = _phone;

    if (_closed) {
      throw const RegistrationOtpException('disposed');
    }

    if (phone == null) {
      throw const RegistrationOtpException('missing_phone');
    }

    return send(
      phoneNumber: phone,
      onCodeSent: onCodeSent,
      onAutomatic: onAutomatic,
      onFailure: onFailure,
      onAutoRetrievalTimeout: onAutoRetrievalTimeout,
    );
  }

  PhoneAuthCredential manualCredential(String input) {
    if (_closed) {
      throw const RegistrationOtpException('disposed');
    }

    if (_sending) {
      throw const RegistrationOtpException('request_in_progress');
    }

    final verificationId = _verificationId;

    if (verificationId == null) {
      throw const RegistrationOtpException('missing_challenge');
    }

    final code = validateCode(input);

    try {
      return _gateway.credential(verificationId: verificationId, smsCode: code);
    } on FirebaseAuthException catch (error) {
      throw RegistrationOtpException(mapError(error.code));
    }
  }

  void reset() {
    _generation++;
    _phone = null;
    _verificationId = null;
    _resendToken = null;
    _sentAt = null;
    _sending = false;
  }

  void dispose() {
    _closed = true;
    reset();
  }
}
