import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'app/app.dart';
import 'core/config/city_runtime.dart';
import 'firebase_options.dart';

const bool useFirebaseEmulators = bool.fromEnvironment(
  'USE_FIREBASE_EMULATORS',
  defaultValue: false,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Use a demo project identity only for the explicit city preview.
  // The normal production and legacy emulator configuration stay unchanged.
  const cityPreview = useFirebaseEmulators && CityRuntime.city;
  await Firebase.initializeApp(
    options: cityPreview
        ? const FirebaseOptions(
            apiKey: 'demo-api-key',
            appId: '1:1234567890:web:1234567890abcdef',
            messagingSenderId: '1234567890',
            projectId: 'demo-rasd',
          )
        : DefaultFirebaseOptions.currentPlatform,
  );

  if (!CityRuntime.validCutoverProject(Firebase.app().options.projectId)) {
    throw StateError('City architecture requires the coordinated Firebase project.');
  }

  if (useFirebaseEmulators) {
    final host = kIsWeb
        ? '127.0.0.1'
        : defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : '127.0.0.1';

    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);

    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: false,
    );
  }

  runApp(const RasdApp());
}
