import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../core/services/auth_service.dart';
import '../core/services/fcm_service.dart';
import '../core/services/notification_destination.dart';
import '../models/app_user.dart';
import '../models/user_role.dart';
import 'router.dart';

class RasdApp extends StatefulWidget {
  const RasdApp({super.key});

  @override
  State<RasdApp> createState() => _RasdAppState();
}

class _RasdAppState extends State<RasdApp> {
  bool hasRestoreError = false;
  bool _sessionRestoreInProgress = false;
  final List<StreamSubscription<RemoteMessage>> _messageSubscriptions = [];
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  String? _pendingNotificationLocation;
  int _notificationRevision = 0;

  @override
  void initState() {
    super.initState();
    roleService.addListener(_onSessionChanged);
    _messageSubscriptions.add(
      FcmService.instance.openedMessages.listen(
        _queueNotification,
        onError: (Object error, [StackTrace? stackTrace]) {
          _reportAsyncError(
            error,
            stackTrace ?? StackTrace.current,
            library: 'FCM notification routing',
            context: 'Handling a notification opened from the background.',
          );
        },
      ),
    );
    _messageSubscriptions.add(
      FcmService.instance.foregroundMessages.listen(
        _showForegroundMessage,
        onError: (Object error, [StackTrace? stackTrace]) {
          _reportAsyncError(
            error,
            stackTrace ?? StackTrace.current,
            library: 'FCM notification routing',
            context: 'Handling a foreground notification.',
          );
        },
      ),
    );
    _readInitialNotification();
    restoreUserSession();
  }

  @override
  void dispose() {
    roleService.removeListener(_onSessionChanged);
    for (final subscription in _messageSubscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  Future<void> _readInitialNotification() async {
    try {
      final message = await FcmService.instance.getInitialMessage();
      if (message != null) _queueNotification(message);
    } catch (error, stackTrace) {
      _reportAsyncError(
        error,
        stackTrace,
        library: 'FCM notification routing',
        context: 'Reading the notification that launched the app.',
      );
    }
  }

  void _reportAsyncError(
    Object error,
    StackTrace stackTrace, {
    required String library,
    required String context,
  }) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: library,
        context: ErrorDescription(context),
      ),
    );
  }

  void _queueNotification(RemoteMessage message) {
    final location = notificationDestination(message.data);
    if (location == null) return;
    _pendingNotificationLocation = location;
    _notificationRevision++;
    _openPendingNotification();
  }

  void _showForegroundMessage(RemoteMessage message) {
    final notification = message.notification;
    final title = notification?.title?.trim();
    final body = notification?.body?.trim();
    final text = [
      title,
      body,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' — ');
    final hasDestination = notificationDestination(message.data) != null;
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(text.isEmpty ? 'وصلك إشعار جديد' : text),
        action: hasDestination
            ? SnackBarAction(
                label: 'عرض',
                onPressed: () => _queueNotification(message),
              )
            : null,
      ),
    );
  }

  void _onSessionChanged() => _openPendingNotification();

  void _openPendingNotification() {
    final location = _pendingNotificationLocation;
    if (location == null ||
        roleService.isRestoringSession ||
        roleService.getCurrentUser() == null) {
      return;
    }

    _pendingNotificationLocation = null;
    final revision = _notificationRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _notificationRevision) return;
      if (roleService.isRestoringSession ||
          roleService.getCurrentUser() == null) {
        _pendingNotificationLocation = location;
        return;
      }
      appRouter.go(location);
    });
  }

  Future<void> restoreUserSession() async {
    if (_sessionRestoreInProgress) return;
    _sessionRestoreInProgress = true;
    setState(() {
      hasRestoreError = false;
    });

    try {
      final result = await AuthService().restoreSession();

      if (!mounted) return;

      if (result == null) {
        roleService.completeSessionRestore(null);
        return;
      }

      final UserRole role;

      if (result.role == 'citizen') {
        role = UserRole.citizen;
      } else if (result.role == 'employee') {
        role = UserRole.employee;
      } else {
        throw StateError('Invalid user role');
      }

      roleService.completeSessionRestore(AppUser(id: result.uid, role: role));
    } catch (error, stackTrace) {
      if (!mounted) return;

      _reportAsyncError(
        error,
        stackTrace,
        library: 'session restoration',
        context: 'Verifying the restored user session.',
      );
      setState(() {
        hasRestoreError = true;
      });
    } finally {
      _sessionRestoreInProgress = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      useMaterial3: true,
    );

    if (hasRestoreError) {
      return MaterialApp(
        title: 'RASD',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: _messengerKey,
        theme: theme,
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Unable to verify your session.'),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _sessionRestoreInProgress
                      ? null
                      : restoreUserSession,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return MaterialApp.router(
      title: 'RASD',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messengerKey,
      routerConfig: appRouter,
      theme: theme,
    );
  }
}
