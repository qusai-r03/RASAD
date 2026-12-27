import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

class ResetPasswordScreen extends StatefulWidget {
  final Future<void> Function(String) onReset;
  const ResetPasswordScreen({super.key, required this.onReset});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  String _t(String arabic, String english) {
    return mounted ? context.bi(arabic, english) : arabic;
  }

  final _formKey = GlobalKey<FormState>();

  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  bool showPassword = false;
  bool showConfirmPassword = false;

  static const navy = Color(0xFF123B5D);
  static const blue = Color(0xFF0057C8);

  @override
  void dispose() {
    passwordController.dispose();
    confirmPasswordController.dispose();
    super.dispose();
  }

  // Password requirements:
  // 1. At least 8 characters
  // 2. At least one number
  // 3. At least one special character
  String? validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return _t('الرجاء إدخال كلمة المرور', 'Please enter your password.');
    }

    if (value.length < 8) {
      return _t(
        'كلمة المرور يجب أن تكون 8 أحرف على الأقل',
        'Password must contain at least 8 characters.',
      );
    }

    if (!RegExp(r'[0-9]').hasMatch(value)) {
      return _t(
        'كلمة المرور يجب أن تحتوي على رقم واحد على الأقل',
        'Password must contain at least one number.',
      );
    }

    if (!RegExp(r'[!@#$%^&*()_+\-=\[\]{};:"\\|,.<>/?~`]').hasMatch(value)) {
      return _t(
        'كلمة المرور يجب أن تحتوي على رمز خاص واحد على الأقل',
        'Password must contain at least one special character.',
      );
    }

    return null;
  }

  bool _saving = false;

  Future<void> submitReset() async {
    FocusScope.of(context).unfocus();
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.onReset(passwordController.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة.',
              'Password changed. Sign in using your new password.',
            ),
          ),
        ),
      );
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(
                'تعذر تأكيد تغيير كلمة المرور. تحقق من الاتصال أو اطلب رمزًا جديدًا.',
                'Unable to confirm password change. Check your connection or request a new code.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: Directionality.of(context),
      child: Scaffold(
        backgroundColor: navy,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Amman background
            Positioned.fill(
              child: Transform.scale(
                scale: 1.25,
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 22,
                ),
                child: Column(
                  children: [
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
                      _t('منصة رصد البلدية', 'RASD Municipality Platform'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 25),

                    Container(
                      width: double.infinity,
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

                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Icon(
                              Icons.password_outlined,
                              size: 55,
                              color: blue,
                            ),

                            const SizedBox(height: 15),

                            Text(
                              _t('تعيين كلمة مرور جديدة', 'Set a new password'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: navy,
                                fontSize: 25,
                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(height: 12),

                            Text(
                              _t(
                                'أدخل كلمة المرور الجديدة ثم أكدها',
                                'Enter and confirm your new password.',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 14,
                              ),
                            ),

                            const SizedBox(height: 15),

                            // Password requirements info
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEAF3FF),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _t(
                                  'يجب أن تحتوي كلمة المرور على:\n• 8 أحرف على الأقل\n• رقم واحد على الأقل\n• رمز خاص واحد على الأقل مثل @ أو # أو !',
                                  'Password requirements:\n• At least 8 characters\n• At least one number\n• At least one special character such as @, # or !',
                                ),
                                style: const TextStyle(
                                  color: navy,
                                  fontSize: 13,
                                  height: 1.7,
                                ),
                              ),
                            ),

                            const SizedBox(height: 25),

                            // New password
                            Text(
                              _t('كلمة المرور الجديدة', 'New password'),
                              style: const TextStyle(
                                color: navy,
                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(height: 8),

                            TextFormField(
                              controller: passwordController,
                              obscureText: !showPassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                hintText: context.bi('كلمة المرور', 'Password'),
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () {
                                    setState(() {
                                      showPassword = !showPassword;
                                    });
                                  },
                                  icon: Icon(
                                    showPassword
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),

                              // New password validation
                              validator: validatePassword,
                            ),

                            const SizedBox(height: 18),

                            // Confirm password
                            Text(
                              _t('تأكيد كلمة المرور', 'Confirm password'),
                              style: const TextStyle(
                                color: navy,
                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(height: 8),

                            TextFormField(
                              controller: confirmPasswordController,
                              obscureText: !showConfirmPassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                hintText: context.bi(
                                  'تأكيد كلمة المرور',
                                  'Confirm Password',
                                ),
                                prefixIcon: const Icon(
                                  Icons.lock_reset_outlined,
                                ),
                                suffixIcon: IconButton(
                                  onPressed: () {
                                    setState(() {
                                      showConfirmPassword =
                                          !showConfirmPassword;
                                    });
                                  },
                                  icon: Icon(
                                    showConfirmPassword
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),

                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return _t(
                                    'الرجاء تأكيد كلمة المرور',
                                    'Please confirm your password.',
                                  );
                                }

                                if (value != passwordController.text) {
                                  return _t(
                                    'كلمتا المرور غير متطابقتين',
                                    'Passwords do not match.',
                                  );
                                }

                                return null;
                              },
                            ),

                            const SizedBox(height: 15),

                            Text(
                              _t(
                                'اختر كلمة مرور جديدة خلال خمس دقائق من التحقق.',
                                'Choose a new password within five minutes of verification.',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.deepOrange,
                                fontSize: 12,
                              ),
                            ),

                            const SizedBox(height: 20),

                            // Submit button
                            SizedBox(
                              height: 55,
                              child: ElevatedButton(
                                onPressed: _saving ? null : submitReset,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: blue,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(
                                  _t(
                                    'تأكيد كلمة المرور الجديدة',
                                    'Confirm new password',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 12),

                            // Back to login
                            TextButton(
                              onPressed: () {
                                Navigator.of(context)
                                    .popUntil((route) => route.isFirst);
                              },
                              child: Text(
                                _t(
                                  'العودة إلى تسجيل الدخول',
                                  'Back to sign in',
                                ),
                                style: const TextStyle(color: blue),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
