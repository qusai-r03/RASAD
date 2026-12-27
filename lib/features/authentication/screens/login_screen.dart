import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/auth_service.dart';
import '../../../app/router.dart';
import '../../../models/user_role.dart';
import 'signup_screen.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  String _t(String arabic, String english) {
    return mounted ? context.bi(arabic, english) : arabic;
  }

  final idController = TextEditingController();
  final passwordController = TextEditingController();

  bool isPasswordVisible = false;

  static const navy = Color(0xFF123B5D);
  static const blue = Color(0xFF0057C8);
  static const double backgroundZoom = 1.25;

  @override
  void dispose() {
    idController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  Future<void> validateLogin() async {
    FocusScope.of(context).unfocus();

    final id = idController.text.trim();
    final password = passwordController.text;

    // Keep Ghazal's input validation.
    if (id.isEmpty) {
      showMessage(
        _t('الرجاء إدخال الرقم الوطني', 'Please enter your national ID.'),
      );
      return;
    }

    if (!RegExp(r'^[0-9]{10}$').hasMatch(id)) {
      showMessage(
        _t(
          'الرقم الوطني يجب أن يتكون من 10 أرقام بالضبط',
          'National ID must contain exactly 10 digits.',
        ),
      );
      return;
    }

    if (password.isEmpty) {
      showMessage(
        _t('الرجاء إدخال كلمة المرور', 'Please enter your password.'),
      );
      return;
    }

    try {
      // Sign in through Firebase Authentication.
      final result = await AuthService().login(
        nationalId: id,
        password: password,
      );

      if (!mounted) return;

      // Identify the user's role.
      final UserRole userRole;

      if (result.role == 'employee') {
        userRole = UserRole.employee;
      } else if (result.role == 'citizen') {
        userRole = UserRole.citizen;
      } else {
        throw StateError('Invalid user role: ${result.role}');
      }

      roleService.setAuthenticatedUser(uid: result.uid, role: userRole);
      // Navigate to the appropriate dashboard.
      context.go('/dashboard');
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;

      if (error.code == 'invalid-credential' ||
          error.code == 'wrong-password' ||
          error.code == 'user-not-found') {
        showMessage(
          _t(
            'الرقم الوطني أو كلمة المرور غير صحيحة',
            'Incorrect national ID or password.',
          ),
        );
      } else {
        showMessage(
          _t(
            'تعذر تسجيل الدخول. يرجى المحاولة مرة أخرى',
            'Unable to sign in. Please try again.',
          ),
        );
      }
    } catch (error, stackTrace) {
      debugPrint('RASD LOGIN ERROR: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;
      showMessage(
        _t(
          'تعذر تسجيل الدخول. تحقق من حالة الحساب',
          'Unable to sign in. Check your account status.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: Directionality.of(context),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: navy,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: navy,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Amman background
              Positioned.fill(
                child: Transform.scale(
                  scale: backgroundZoom,
                  alignment: Alignment.bottomCenter,
                  child: Image.asset(
                    'assets/images/amman_background.png',
                    fit: BoxFit.cover,
                    alignment: Alignment.bottomCenter,
                  ),
                ),
              ),

              // Blue overlay
              Positioned.fill(child: Container(color: const Color(0x26091F38))),

              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Column(
                          children: [
                            const SizedBox(height: 22),

                            // RASD logo
                            SizedBox(
                              width: 245,
                              height: 175,
                              child: Image.asset(
                                'assets/images/rasd_logo_blue.png',
                                fit: BoxFit.contain,
                              ),
                            ),

                            const SizedBox(height: 5),

                            Text(
                              _t(
                                'منصة رصد البلدية',
                                'RASD Municipality Platform',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                shadows: [
                                  Shadow(color: Colors.black54, blurRadius: 6),
                                ],
                              ),
                            ),

                            const SizedBox(height: 25),

                            // White login card
                            Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              constraints: const BoxConstraints(maxWidth: 450),
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(30),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black26,
                                    blurRadius: 20,
                                    offset: Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    _t('تسجيل الدخول', 'Sign in'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 27,
                                      fontWeight: FontWeight.bold,
                                      color: navy,
                                    ),
                                  ),

                                  const SizedBox(height: 12),

                                  Text(
                                    _t(
                                      'ادخل إلى حسابك لمتابعة البلاغات والمشكلات في مدينتك',
                                      'Sign in to track reports and issues in your city.',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: Colors.grey,
                                      height: 1.5,
                                    ),
                                  ),

                                  const SizedBox(height: 25),

                                  // ID field
                                  Text(
                                    _t('رقم الحساب (ID)', 'Account ID'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: navy,
                                    ),
                                  ),

                                  const SizedBox(height: 8),

                                  TextField(
                                    controller: idController,
                                    keyboardType: TextInputType.number,
                                    textDirection: TextDirection.ltr,
                                    textAlign: context.isArabic
                                        ? TextAlign.right
                                        : TextAlign.left,
                                    textInputAction: TextInputAction.next,
                                    autocorrect: false,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(10),
                                    ],
                                    decoration: InputDecoration(
                                      hintText: context.bi(
                                        'رقم وطني من 10 أرقام',
                                        '10-digit ID',
                                      ),
                                      prefixIcon: const Icon(
                                        Icons.badge_outlined,
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: const BorderSide(
                                          color: blue,
                                          width: 2,
                                        ),
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 18),

                                  // Password field
                                  Text(
                                    _t('كلمة المرور', 'Password'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: navy,
                                    ),
                                  ),

                                  const SizedBox(height: 8),

                                  TextField(
                                    controller: passwordController,
                                    obscureText: !isPasswordVisible,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => validateLogin(),
                                    decoration: InputDecoration(
                                      hintText: _t('كلمة المرور', 'Password'),
                                      prefixIcon: const Icon(
                                        Icons.lock_outline,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      suffixIcon: IconButton(
                                        icon: Icon(
                                          isPasswordVisible
                                              ? Icons.visibility_off
                                              : Icons.visibility,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            isPasswordVisible =
                                                !isPasswordVisible;
                                          });
                                        },
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  // Forgot password
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: TextButton(
                                      onPressed: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                const ForgotPasswordScreen(),
                                          ),
                                        );
                                      },
                                      child: Text(
                                        _t(
                                          'نسيت كلمة المرور؟',
                                          'Forgot password?',
                                        ),
                                        style: const TextStyle(color: blue),
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 18),

                                  // Login button
                                  SizedBox(
                                    height: 55,
                                    child: ElevatedButton(
                                      onPressed: validateLogin,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: blue,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        _t('تسجيل الدخول', 'Sign in'),
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  // Sign Up button
                                  SizedBox(
                                    height: 55,
                                    child: OutlinedButton(
                                      onPressed: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                const SignupScreen(),
                                          ),
                                        );
                                      },
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: blue,
                                        side: const BorderSide(
                                          color: blue,
                                          width: 2,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        _t('إنشاء حساب', 'Create account'),
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 30),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
