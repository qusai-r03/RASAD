import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/city_runtime.dart';

class FcmService {
  FcmService({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  static final FcmService instance = FcmService();
  static bool get supported =>
      const bool.fromEnvironment('ENABLE_FCM') &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !CityRuntime.useEmulators;

  final FirebaseMessaging _messaging;
  Future<void> _tail = Future.value();
  StreamSubscription<String>? _registration;
  String? _desiredUid;
  String? _ownerUid;
  final Set<String> _fids = {};
  String? _activeFid;
  bool _askedPermission = false;
  bool _needsUnregister = true;
  int _revision = 0;

  Stream<RemoteMessage> get foregroundMessages => FirebaseMessaging.onMessage;
  Stream<RemoteMessage> get openedMessages =>
      FirebaseMessaging.onMessageOpenedApp;
  Stream<String> get registeredFids => _messaging.onRegistered;
  Stream<String> get unregisteredFids => _messaging.onUnregistered;
  Future<RemoteMessage?> getInitialMessage() => _messaging.getInitialMessage();

  Future<NotificationSettings> requestPermission() async {
    final settings = await _messaging.requestPermission();
    await _messaging.setAutoInitEnabled(false);
    return settings;
  }

  Future<void> register() => _messaging.register();

  Future<void> unregister() async {
    await _messaging.setAutoInitEnabled(false);
    await _messaging.unregister();
  }

  Future<void> _serialize(Future<void> Function() operation) {
    _tail = _tail.then((_) async {
      try {
        await operation();
      } catch (_) {
        // Optional push must never prevent login, logout or in-app alerts.
        debugPrint('RASD push operation deferred');
      }
    });
    return _tail;
  }

  bool _current(String uid, int revision) =>
      _revision == revision &&
      _desiredUid == uid &&
      FirebaseAuth.instance.currentUser?.uid == uid;

  Future<void> syncCitizen(String uid) {
    if (!supported) return Future.value();
    if (_desiredUid != uid) {
      _desiredUid = uid;
      _revision++;
    }
    final revision = _revision;
    return _serialize(() async {
      if (!_current(uid, revision)) return;
      if (_ownerUid != null && _ownerUid != uid) {
        await _release();
      }
      if (!_current(uid, revision)) return;
      final ask = !_askedPermission;
      _askedPermission = true;
      final permission =
          await (ask
                  ? requestPermission()
                  : _messaging.getNotificationSettings())
              .timeout(const Duration(seconds: 30));
      if (!_current(uid, revision)) return;
      if (permission.authorizationStatus != AuthorizationStatus.authorized &&
          permission.authorizationStatus != AuthorizationStatus.provisional) {
        await _release();
        return;
      }
      _ownerUid = uid;
      final activeFid = _activeFid;
      if (activeFid != null) {
        await _renew(uid, activeFid, revision);
        return;
      }
      await _registration?.cancel();
      _registration = registeredFids.listen((fid) {
        unawaited(
          _serialize(() async {
            if (!_current(uid, revision)) return;
            if (!RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(fid)) return;
            // Keep track even when the network response is lost.
            _fids.add(fid);
            _activeFid = fid;
            await _renew(uid, fid, revision);
          }),
        );
      }, onError: (Object _) => debugPrint('RASD push registration deferred'));
      _needsUnregister = true;
      await register().timeout(const Duration(seconds: 15));
    });
  }

  /// Call before Firebase signs out so the authenticated deletion can finish.
  Future<void> detach() {
    if (!supported) return Future.value();
    _desiredUid = null;
    _revision++;
    return _serialize(_release);
  }

  Future<void> _release() async {
    await _registration?.cancel();
    _registration = null;
    final uid = _ownerUid;
    if (uid != null) {
      for (final fid in _fids) {
        try {
          await _request('DELETE', uid, fid);
        } catch (_) {
          debugPrint('RASD push removal deferred');
        }
      }
    }
    _fids.clear();
    _activeFid = null;
    _ownerUid = null;
    if (_needsUnregister) {
      await unregister().timeout(const Duration(seconds: 15));
      _needsUnregister = false;
    }
  }

  Future<void> _renew(String uid, String fid, int revision) async {
    if (!_current(uid, revision)) return;
    await _request('PUT', uid, fid);
    for (final old in _fids.toList()) {
      if (old == fid || !_current(uid, revision)) continue;
      await _request('DELETE', uid, old);
      _fids.remove(old);
    }
  }

  Future<void> _request(String method, String uid, String fid) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    const base = CityRuntime.apiBaseUrl;
    if (user == null ||
        user.uid != uid ||
        auth.app.options.projectId != CityRuntime.productionProjectId ||
        !CityRuntime.isValidBackendUrl(base)) {
      throw StateError('Invalid push session');
    }
    final token = await user.getIdToken().timeout(const Duration(seconds: 10));
    if (token == null || token.isEmpty || auth.currentUser?.uid != uid) {
      throw StateError('Invalid push credentials');
    }
    final request =
        http.Request(
            method,
            Uri.parse(
              '${base.replaceFirst(RegExp(r'/+$'), '')}/me/push-device',
            ),
          )
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $token'
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode({'fid': fid});
    final client = http.Client();
    try {
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('Push registration failed');
      }
    } finally {
      client.close();
    }
  }
}
