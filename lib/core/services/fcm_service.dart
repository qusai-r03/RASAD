import 'package:firebase_messaging/firebase_messaging.dart';

class FcmService {
  FcmService({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  static final FcmService instance = FcmService();

  final FirebaseMessaging _messaging;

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
}
