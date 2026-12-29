import 'package:flutter/foundation.dart';

import '../config/city_runtime.dart';
import 'session_api_service.dart';
import 'fcm_service.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RasdLoginResult {
  final String uid;
  final String role;

  const RasdLoginResult({required this.uid, required this.role});
}

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  User? get currentUser => _auth.currentUser;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // Internal Firebase login identifier.
  // The user enters only their National ID.
  String _internalEmail(String nationalId) {
    if (!RegExp(r'^[0-9]{10}$').hasMatch(nationalId)) {
      throw const FormatException('National ID must contain exactly 10 digits');
    }

    return '$nationalId@rasd.invalid';
  }

  Future<RasdLoginResult> _verifyBackendSession(User user) async {
    if (!CityRuntime.allowsProject(_auth.app.options.projectId)) {
      throw const SessionApiException('invalid_project');
    }

    final token = await user.getIdToken();

    if (token == null || token.isEmpty) {
      throw const SessionApiException('missing_credentials');
    }

    final session = await SessionApiService().verify(
      token: token,
      uid: user.uid,
      emulator: CityRuntime.useEmulators,
      android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
      baseUrl: CityRuntime.apiBaseUrl,
    );

    if (_auth.currentUser?.uid != user.uid) {
      throw const SessionApiException('session_changed');
    }

    return RasdLoginResult(uid: session.uid, role: session.role);
  }

  Future<RasdLoginResult> login({
    required String nationalId,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: _internalEmail(nationalId),
      password: password,
    );

    final uid = credential.user!.uid;

    try {
      if (CityRuntime.sessionApiEnabled) {
        return await _verifyBackendSession(credential.user!);
      }

      // Check whether this user is an employee.
      final employee = await _db.collection('employees').doc(uid).get();

      if (employee.exists) {
        final data = employee.data()!;

        if (data['nationalId'] != nationalId ||
            data['role'] != 'employee' ||
            data['accountStatus'] != 'active') {
          throw StateError('Employee account is not active');
        }

        return RasdLoginResult(uid: uid, role: 'employee');
      }

      // Otherwise check citizen accounts.
      final citizen = await _db.collection('citizens').doc(uid).get();

      if (citizen.exists) {
        final data = citizen.data()!;

        if (data['nationalId'] != nationalId ||
            data['role'] != 'citizen' ||
            data['accountStatus'] != 'active') {
          throw StateError('Citizen account is not active');
        }

        return RasdLoginResult(uid: uid, role: 'citizen');
      }

      throw StateError('RASD account not found');
    } catch (_) {
      await signOut();
      rethrow;
    }
  }

  Future<RasdLoginResult?> restoreSession() async {
    final user = _auth.currentUser;

    if (user == null) {
      return null;
    }

    if (CityRuntime.sessionApiEnabled) {
      try {
        return await _verifyBackendSession(user);
      } on SessionApiException catch (error) {
        if (error.code == 'unauthorized' ||
            error.code == 'access_denied' ||
            error.code == 'invalid_session' ||
            error.code == 'invalid_role') {
          if (_auth.currentUser?.uid == user.uid) {
            await signOut();
          }
          return null;
        }
        rethrow;
      }
    }

    final uid = user.uid;

    final employee = await _db.collection('employees').doc(uid).get();

    if (employee.exists) {
      final data = employee.data()!;

      if (data['role'] != 'employee' ||
          data['accountStatus'] != 'active' ||
          user.email != '${data['nationalId']}@rasd.invalid') {
        throw StateError('Invalid employee account');
      }

      return RasdLoginResult(uid: uid, role: 'employee');
    }

    final citizen = await _db.collection('citizens').doc(uid).get();

    if (citizen.exists) {
      final data = citizen.data()!;

      if (data['role'] != 'citizen' ||
          data['accountStatus'] != 'active' ||
          user.email != '${data['nationalId']}@rasd.invalid') {
        throw StateError('Invalid citizen account');
      }

      return RasdLoginResult(uid: uid, role: 'citizen');
    }

    throw StateError('RASD account not found');
  }

  Future<void> signOut() async {
    if (FcmService.supported) {
      await FcmService.instance.detach();
    }
    await _auth.signOut();
  }
}
