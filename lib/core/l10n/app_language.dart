import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppLanguage {
  static const String _key = 'rasd_app_language';

  static final ValueNotifier<Locale> locale = ValueNotifier(const Locale('ar'));

  static const supportedLocales = [Locale('ar'), Locale('en')];

  static Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final language = prefs.getString(_key);

      locale.value = language == 'en' ? const Locale('en') : const Locale('ar');
    } catch (_) {
      locale.value = const Locale('ar');
    }
  }

  static Future<void> setLanguage(String language) async {
    if (language != 'ar' && language != 'en') {
      throw ArgumentError('Unsupported language');
    }

    final prefs = await SharedPreferences.getInstance();

    final saved = await prefs.setString(_key, language);

    if (!saved) {
      throw StateError('Unable to save language');
    }

    locale.value = Locale(language);
  }
}
