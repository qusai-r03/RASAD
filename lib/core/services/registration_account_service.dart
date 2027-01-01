import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../config/city_runtime.dart';
import 'registration_api_service.dart';
import 'registration_otp_service.dart';

class RegistrationAccountException implements Exception {
  final String code;

  const RegistrationAccountException(this.code);

  @override
  String toString() => 'RegistrationAccountException($code)';
}

class RegistrationAccount {
  final String uid;
  final String? phoneNumber;
  final String? email;
  final bool isNew;
  final bool hasPassword;

  const RegistrationAccount({
    required this.uid,
    required this.phoneNumber,
    required this.email,
    required this.isNew,
    required this.hasPassword,
  });
}

abstract class RegistrationAccountGateway {
  Future<RegistrationAccount> verifyPhone(PhoneAuthCredential credential);

  Future<RegistrationAccount> linkPassword({
    required String uid,
    required String email,
    required String password,
  });

  Future<void> verifyExistingPassword({
    required String uid,
    required String email,
    required String password,
  });

  Future<String> getToken(String uid);

  Future<String> getFreshToken(String uid);

  Future<void> signOut();
}

class FirebaseRegistrationAccountGateway implements RegistrationAccountGateway {
  final FirebaseAuth _auth;

  FirebaseRegistrationAccountGateway._(this._auth);

  static Future<FirebaseRegistrationAccountGateway>? _initializing;

  static Future<FirebaseRegistrationAccountGateway> create() {
    return _initializing ??= _initialize().onError((
      Object error,
      StackTrace stack,
    ) {
      _initializing = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  static Future<FirebaseRegistrationAccountGateway> _initialize() async {
    const name = 'rasd-registration';

    final primary = Firebase.app();

    if (!CityRuntime.allowsProject(primary.options.projectId)) {
      throw const RegistrationAccountException('invalid_project');
    }

    final matches = Firebase.apps.where((app) => app.name == name);

    final secondary = matches.isEmpty
        ? await Firebase.initializeApp(name: name, options: primary.options)
        : matches.first;

    if (secondary.options.projectId != primary.options.projectId ||
        secondary.options.appId != primary.options.appId) {
      throw const RegistrationAccountException('invalid_project');
    }

    final auth = FirebaseAuth.instanceFor(app: secondary);

    if (CityRuntime.useEmulators) {
      final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? '10.0.2.2'
          : '127.0.0.1';

      await auth.useAuthEmulator(host, 9099);
    }

    await auth.signOut();

    return FirebaseRegistrationAccountGateway._(auth);
  }

  RegistrationOtpService createOtpService() {
    return RegistrationOtpService(
      gateway: FirebaseRegistrationOtpGateway(auth: _auth),
    );
  }

  User _requireUser(String uid) {
    final user = _auth.currentUser;

    if (user == null || user.uid != uid) {
      throw const RegistrationAccountException('session_changed');
    }

    return user;
  }

  RegistrationAccount _account(User user, bool isNew) {
    return RegistrationAccount(
      uid: user.uid,
      phoneNumber: user.phoneNumber,
      email: user.email,
      isNew: isNew,
      hasPassword: user.providerData.any(
        (provider) => provider.providerId == 'password',
      ),
    );
  }

  @override
  Future<RegistrationAccount> verifyPhone(
    PhoneAuthCredential credential,
  ) async {
    final result = await _auth.signInWithCredential(credential);

    final user = result.user;

    if (user == null || user.uid.isEmpty) {
      throw const RegistrationAccountException('missing_user');
    }

    return _account(user, result.additionalUserInfo?.isNewUser == true);
  }

  @override
  Future<RegistrationAccount> linkPassword({
    required String uid,
    required String email,
    required String password,
  }) async {
    final user = _requireUser(uid);

    if (user.email != null ||
        user.providerData.any(
          (provider) => provider.providerId == 'password',
        )) {
      throw const RegistrationAccountException('existing_account');
    }

    final credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );

    final result = await user.linkWithCredential(credential);

    if (result.user?.uid != uid) {
      throw const RegistrationAccountException('session_changed');
    }

    await _requireUser(uid).reload();

    return _account(_requireUser(uid), false);
  }

  @override
  Future<void> verifyExistingPassword({
    required String uid,
    required String email,
    required String password,
  }) async {
    final user = _requireUser(uid);

    if (user.email == null) {
      // Admin password updates may invalidate refresh tokens. Sign in again
      // on the isolated auth instance and require the original phone UID.
      final phone = user.phoneNumber;
      final result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final current = _requireUser(uid);
      if (result.user?.uid != uid ||
          phone == null ||
          current.phoneNumber != phone ||
          current.email != email ||
          !current.providerData.any((p) => p.providerId == 'password')) {
        throw const RegistrationAccountException('session_changed');
      }
      return;
    }
    if (user.email != email ||
        !user.providerData.any(
          (provider) => provider.providerId == 'password',
        )) {
      throw const RegistrationAccountException('existing_account');
    }

    final credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );

    final result = await user.reauthenticateWithCredential(credential);

    if (result.user?.uid != uid) {
      throw const RegistrationAccountException('session_changed');
    }

    final current = _requireUser(uid);

    if (current.email != email) {
      throw const RegistrationAccountException('session_changed');
    }
  }

  @override
  Future<String> getToken(String uid) async {
    final user = _requireUser(uid);

    final token = await user.getIdToken(false);

    _requireUser(uid);

    if (token == null || token.trim().isEmpty) {
      throw const RegistrationAccountException('missing_token');
    }

    return token;
  }

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<String> getFreshToken(String uid) async {
    final user = _requireUser(uid);
    final token = await user.getIdToken(true);

    _requireUser(uid);

    if (token == null || token.trim().isEmpty) {
      throw const RegistrationAccountException('missing_token');
    }

    return token;
  }
}

class RegistrationAccountService {
  final RegistrationAccountGateway gateway;
  final RegistrationApiService api;

  final bool emulator;
  final bool android;
  final String baseUrl;

  bool _busy = false;
  bool _completed = false;

  String? _pendingRegistrationUid;
  String? _pendingNationalId;
  String? _pendingPhone;
  DateTime? _pendingSince;

  void _clearPendingRegistration() {
    _pendingRegistrationUid = null;
    _pendingNationalId = null;
    _pendingPhone = null;
    _pendingSince = null;
  }

  bool _canResumePhoneOnly({
    required RegistrationAccount account,
    required String nationalId,
    required String phone,
  }) {
    final started = _pendingSince;

    if (started == null) {
      return false;
    }

    final elapsed = DateTime.now().difference(started);

    if (elapsed.isNegative || elapsed >= const Duration(minutes: 10)) {
      _clearPendingRegistration();
      return false;
    }

    return !account.isNew &&
        !account.hasPassword &&
        account.email == null &&
        account.uid == _pendingRegistrationUid &&
        nationalId == _pendingNationalId &&
        phone == _pendingPhone &&
        account.phoneNumber == phone;
  }

  RegistrationAccountService({
    required this.gateway,
    required this.api,
    required this.emulator,
    required this.android,
    required this.baseUrl,
  });

  bool get isBusy => _busy;
  bool get completed => _completed;

  static String internalEmail(String nationalId) {
    if (!RegExp(r'^[0-9]{10}$').hasMatch(nationalId)) {
      throw const RegistrationAccountException('invalid_national_id');
    }

    return '$nationalId@rasd.invalid';
  }

  static void validatePassword(String password, String confirmation) {
    if (password.length < 8 ||
        password.length > 128 ||
        password.trim().isEmpty) {
      throw const RegistrationAccountException('invalid_password');
    }

    if (password != confirmation) {
      throw const RegistrationAccountException('password_mismatch');
    }
  }

  static String firebaseError(String code) {
    switch (code) {
      case 'email-already-in-use':
      case 'account-exists-with-different-credential':
      case 'credential-already-in-use':
      case 'provider-already-linked':
        return 'existing_account';

      case 'invalid-verification-code':
        return 'incorrect_code';

      case 'session-expired':
      case 'invalid-verification-id':
        return 'expired_code';

      case 'wrong-password':
      case 'invalid-credential':
      case 'user-mismatch':
        return 'existing_account';

      case 'weak-password':
        return 'invalid_password';

      case 'network-request-failed':
        return 'network_error';

      case 'too-many-requests':
        return 'rate_limited';

      case 'operation-not-allowed':
        return 'provider_disabled';

      default:
        return 'authentication_failed';
    }
  }

  Future<String> completeRegistration({
    required CitizenIdentity identity,
    required String phoneNumber,
    required String password,
    required String confirmPassword,
    required PhoneAuthCredential credential,
  }) async {
    if (_busy) {
      throw const RegistrationAccountException('request_in_progress');
    }

    if (_completed) {
      throw const RegistrationAccountException('already_completed');
    }

    _busy = true;

    bool authenticationStarted = false;

    try {
      identity.toJson();

      validatePassword(password, confirmPassword);

      final normalizedPhone = RegistrationApiService.normalizePhone(
        phoneNumber,
      );

      final email = internalEmail(identity.nationalId);

      // Reject unavailable or unsafe API configuration before
      // creating a Firebase Authentication account.
      RegistrationApiService.buildEndpoint(
        emulator: emulator,
        android: android,
        baseUrl: baseUrl,
        completion: true,
      );

      authenticationStarted = true;

      final account = await gateway.verifyPhone(credential);

      if (account.uid.trim().isEmpty) {
        throw const RegistrationAccountException('missing_user');
      }

      if (account.phoneNumber != normalizedPhone) {
        throw const RegistrationAccountException('phone_mismatch');
      }

      final resumePhoneOnly = _canResumePhoneOnly(
        account: account,
        nationalId: identity.nationalId,
        phone: normalizedPhone,
      );

      // Only the trusted hosted API may assess a previously interrupted
      // phone-only signup. Existing password accounts still require reauth.
      final serverLink =
          !emulator &&
          baseUrl == CityRuntime.hostedBackendUrl &&
          !account.hasPassword &&
          account.email == null;
      final needsLink = account.isNew || resumePhoneOnly || serverLink;

      if (needsLink) {
        if (account.hasPassword || account.email != null) {
          throw const RegistrationAccountException('existing_account');
        }

        if (account.isNew) {
          _pendingRegistrationUid = account.uid;
          _pendingNationalId = identity.nationalId;
          _pendingPhone = normalizedPhone;
          _pendingSince = DateTime.now();
        }
      } else {
        if (!account.hasPassword || account.email != email) {
          throw const RegistrationAccountException('existing_account');
        }
      }

      final phoneToken = await gateway.getToken(account.uid);

      if (phoneToken.trim().isEmpty) {
        throw const RegistrationAccountException('missing_token');
      }

      final registrationAuthorization = await api.authorizeCitizen(
        identity: identity,
        phoneNumber: normalizedPhone,
        token: phoneToken,
        initialPassword: serverLink ? password : null,
        emulator: emulator,
        android: android,
        baseUrl: baseUrl,
      );

      if (needsLink && !serverLink) {
        final linked = await gateway.linkPassword(
          uid: account.uid,
          email: email,
          password: password,
        );

        if (linked.uid != account.uid) {
          throw const RegistrationAccountException('session_changed');
        }

        if (linked.email != email ||
            !linked.hasPassword ||
            linked.phoneNumber != normalizedPhone) {
          throw const RegistrationAccountException('link_failed');
        }
      } else {
        await gateway.verifyExistingPassword(
          uid: account.uid,
          email: email,
          password: password,
        );
      }

      final token = await gateway.getFreshToken(account.uid);

      if (token.trim().isEmpty) {
        throw const RegistrationAccountException('missing_token');
      }

      _clearPendingRegistration();

      Future<void> submitProfile() {
        return api.completeCitizen(
          registrationAuthorization: registrationAuthorization,
          identity: identity,
          phoneNumber: normalizedPhone,
          token: token,
          uid: account.uid,
          emulator: emulator,
          android: android,
          baseUrl: baseUrl,
        );
      }

      try {
        await submitProfile();
      } on RegistrationApiException catch (error) {
        const retryable = {'network_error', 'timeout', 'service_unavailable'};

        if (!retryable.contains(error.code)) {
          rethrow;
        }

        // The backend validates the same authenticated UID and
        // registration details before accepting a repeated request.
        await Future<void>.delayed(const Duration(milliseconds: 400));

        await submitProfile();
      }

      _completed = true;

      return account.uid;
    } on FirebaseAuthException catch (error) {
      throw RegistrationAccountException(firebaseError(error.code));
    } finally {
      try {
        if (authenticationStarted) {
          await gateway.signOut();
        }
      } finally {
        _busy = false;
      }
    }
  }
}
