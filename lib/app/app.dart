import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/l10n/app_language.dart';
import '../core/services/auth_service.dart';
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

  @override
  void initState() {
    super.initState();
    restoreUserSession();
  }

  Future<void> restoreUserSession() async {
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
