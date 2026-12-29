import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/l10n/app_language.dart';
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

class _RasdAppState extends State<RasdApp> with WidgetsBindingObserver {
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
    if (FcmService.supported) {
      WidgetsBinding.instance.addObserver(this);
      _listenForNotifications();
    }
    restoreUserSession();
  }

  void _listenForNotifications() {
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    if (!mounted) return;
    final location = notificationDestination(message.data);
    if (location == null) return;
    _pendingNotificationLocation = location;
    _notificationRevision++;
    _openPendingNotification();
  }

  void _showForegroundMessage(RemoteMessage message) {
    final user = roleService.getCurrentUser();
    if (!mounted || user == null || user.role != UserRole.citizen) return;
    if (notificationDestination(message.data) == null) return;
    final arabic = AppLanguage.locale.value.languageCode == 'ar';
    final notification = message.notification;
    final title = notification?.title?.trim();
    final body = notification?.body?.trim();
    final text = [
      title,
      body,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' — ');
    final fallback = arabic ? 'وصلك إشعار جديد' : 'New notification';
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(text.isEmpty ? fallback : text),
        action: SnackBarAction(
          label: arabic ? 'عرض' : 'View',
          onPressed: () {
            if (identical(user, roleService.getCurrentUser())) {
              _queueNotification(message);
            }
          },
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && FcmService.supported) {
      _syncPushSession();
    }
  }

  void _syncPushSession() {
    if (roleService.isRestoringSession) return;
    final user = roleService.getCurrentUser();
    if (user != null && user.role == UserRole.citizen) {
      unawaited(FcmService.instance.syncCitizen(user.id));
    } else {
      unawaited(FcmService.instance.detach());
    }
  }

  void _onSessionChanged() {
    _syncPushSession();
    _notificationRevision++;
    _messengerKey.currentState?.clearSnackBars();
    _openPendingNotification();
  }

  void _openPendingNotification() {
    final location = _pendingNotificationLocation;
    if (location == null || roleService.isRestoringSession) return;
    _pendingNotificationLocation = null;
    final user = roleService.getCurrentUser();
    if (user == null || user.role != UserRole.citizen) return;

    final revision = _notificationRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _notificationRevision) return;
      if (!identical(user, roleService.getCurrentUser())) return;
      appRouter.go(location);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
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
    } catch (_) {
      if (!mounted) return;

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

    return ValueListenableBuilder<Locale>(
      valueListenable: AppLanguage.locale,
      builder: (context, locale, child) {
        final isArabic = locale.languageCode == 'ar';

        if (hasRestoreError) {
          return MaterialApp(
            title: 'RASD',
            debugShowCheckedModeBanner: false,
            theme: theme,
            locale: locale,
            supportedLocales: AppLanguage.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isArabic
                          ? 'تعذر التحقق من جلسة تسجيل الدخول.'
                          : 'Unable to verify your session.',
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: restoreUserSession,
                      child: Text(isArabic ? 'إعادة المحاولة' : 'Retry'),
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
          locale: locale,
          supportedLocales: AppLanguage.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
        );
      },
    );
  }
}
