import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/config/city_runtime.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/registration_account_service.dart';
import '../../../core/services/registration_api_service.dart';
import '../../../core/services/registration_otp_service.dart';
import '../../../models/user_role.dart';

import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

import 'package:flutter/services.dart';

import 'otp_verification_screen.dart';

// Android debug builds allow hosted signup unless explicitly disabled.
bool signupAllowed(String projectId) {
  if (!CityRuntime.allowsProject(projectId)) return false;
  if (CityRuntime.useEmulators) return true;
  return kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      const bool.fromEnvironment('RASD_DEMO_SIGNUP', defaultValue: true) &&
      CityRuntime.apiBaseUrl == CityRuntime.hostedBackendUrl;
}

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  String _t(String arabic, String english) {
    return mounted ? context.bi(arabic, english) : arabic;
  }

  final _formKey = GlobalKey<FormState>();

  final firstNameController = TextEditingController();
  final lastNameController = TextEditingController();
  final dobController = TextEditingController();
  final phoneController = TextEditingController();
  final idController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  DateTime? selectedDate;

  bool isPasswordVisible = false;
  bool isConfirmPasswordVisible = false;

  static const navy = Color(0xFF123B5D);
  static const blue = Color(0xFF0057C8);
  static const double backgroundZoom = 1.25;

  @override
  void dispose() {
    _registrationOtp?.dispose();
    firstNameController.dispose();
    lastNameController.dispose();
    dobController.dispose();
    phoneController.dispose();
    idController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> selectDateOfBirth() async {
    final now = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 18),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: _t('اختر تاريخ الميلاد', 'Select date of birth'),
      cancelText: _t('إلغاء', 'Cancel'),
      confirmText: _t('تأكيد', 'Confirm'),
    );

    if (date != null && mounted) {
      setState(() {
        selectedDate = date;

        dobController.text =
            '${date.year}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';
      });
    }
  }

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

    if (!RegExp(r'[^a-zA-Z0-9\s]').hasMatch(value)) {
      return _t(
        'كلمة المرور يجب أن تحتوي على رمز خاص واحد على الأقل',
        'Password must contain at least one special character.',
      );
    }

    return null;
  }

  bool _registering = false;
  bool _finishing = false;

  RegistrationOtpService? _registrationOtp;

  void _registrationMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _registrationError(Object error) {
    final String code;

    if (error is RegistrationApiException) {
      code = error.code;
    } else if (error is RegistrationAccountException) {
      code = error.code;
    } else if (error is RegistrationOtpException) {
      code = error.code;
    } else {
      code = 'unknown';
    }

    switch (code) {
      case 'identity_rejected':
        return _t(
          'تعذر التحقق من البيانات المدخلة. يرجى مراجعتها.',
          'Unable to verify your information. Please review it.',
        );
      case 'invalid_name':
        return _t(
          'يرجى إدخال الاسم الأول واسم العائلة.',
          'Please enter your first and last names.',
        );
      case 'invalid_birth_date':
        return _t(
          'يرجى التأكد من تاريخ الميلاد.',
          'Please check your date of birth.',
        );
      case 'invalid_national_id':
        return _t(
          'الرقم الوطني يجب أن يتكون من 10 أرقام.',
          'National ID must contain 10 digits.',
        );
      case 'invalid_phone':
        return _t(
          'يرجى إدخال رقم هاتف صحيح.',
          'Please enter a valid phone number.',
        );
      case 'invalid_password':
        return _t('كلمة المرور غير صالحة.', 'Invalid password.');
      case 'password_mismatch':
        return _t('كلمتا المرور غير متطابقتين.', 'Passwords do not match.');
      case 'incorrect_code':
      case 'invalid_code':
        return _t('رمز التحقق غير صحيح.', 'Incorrect verification code.');
      case 'expired_code':
        return _t(
          'انتهت صلاحية الرمز. يرجى طلب رمز جديد.',
          'The code expired. Request a new code.',
        );
      case 'existing_account':
      case 'registration_conflict':
      case 'phone_in_use':
        return _t(
          'تعذر إنشاء الحساب. يرجى مراجعة البيانات أو تسجيل الدخول.',
          'Unable to create the account. Review your details or sign in.',
        );
      case 'resend_cooldown':
        return _t(
          'يرجى الانتظار قبل إعادة إرسال الرمز.',
          'Please wait before resending the code.',
        );
      case 'rate_limited':
        return _t(
          'محاولات كثيرة. يرجى المحاولة لاحقاً.',
          'Too many attempts. Please try again later.',
        );
      case 'network_error':
      case 'timeout':
        return _t(
          'تعذر الاتصال بالخادم. تحقق من اتصال الإنترنت.',
          'Unable to connect to the server. Check your internet connection.',
        );
      case 'configuration':
        return _t(
          'التسجيل غير مفعّل في إعدادات هذه النسخة.',
          'Registration is not enabled in this build.',
        );
      case 'app_configuration':
      case 'phone_auth_disabled':
        return _t(
          'تحقق من إعدادات التحقق بالهاتف في Firebase.',
          'Check Firebase phone authentication settings.',
        );
      case 'quota_exceeded':
        return _t(
          'تم بلوغ حد رسائل التحقق. يرجى المحاولة لاحقاً.',
          'Verification message limit reached. Try again later.',
        );
      case 'service_unavailable':
        return _t(
          'خدمة التسجيل غير متاحة حالياً.',
          'Registration is currently unavailable.',
        );
      default:
        return _t(
          'تعذر إتمام التسجيل. يرجى المحاولة لاحقاً.',
          'Unable to complete registration. Please retry later.',
        );
    }
  }

  Future<void> validateSignup() async {
    FocusScope.of(context).unfocus();

    if (_registering || !_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _registering = true);

    RegistrationOtpService? activeOtp;

    try {
      if (!signupAllowed(Firebase.app().options.projectId)) {
        throw const RegistrationApiException('configuration');
      }

      final identity = CitizenIdentity(
        firstName: firstNameController.text,
        lastName: lastNameController.text,
        nationalId: idController.text.trim(),
        dateOfBirth: dobController.text.trim(),
      );

      final password = passwordController.text;
      final confirmation = confirmPasswordController.text;

      RegistrationAccountService.validatePassword(password, confirmation);

      final phone = RegistrationApiService.normalizePhone(phoneController.text);

      final android =
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

      final api = RegistrationApiService();

      await api
          .verifyCitizen(
            identity: identity,
            emulator: CityRuntime.useEmulators,
            android: android,
            baseUrl: CityRuntime.apiBaseUrl,
          )
          .timeout(
            const Duration(seconds: 100),
            onTimeout: () => throw const RegistrationApiException('timeout'),
          );

      if (!mounted) return;

      final gateway = await FirebaseRegistrationAccountGateway.create().timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw const RegistrationApiException('timeout'),
      );

      if (!mounted) return;

      final otp = gateway.createOtpService();

      activeOtp = otp;
      _registrationOtp = otp;

      final account = RegistrationAccountService(
        gateway: gateway,
        api: api,
        emulator: CityRuntime.useEmulators,
        android: android,
        baseUrl: CityRuntime.apiBaseUrl,
      );

      final finished = Completer<void>();

      bool opened = false;
      bool cancelled = false;

      void endFlow() {
        if (!finished.isCompleted) {
          finished.complete();
        }
      }

      Future<void> finish(PhoneAuthCredential credential) async {
        if (_finishing || cancelled || !mounted || account.completed) {
          return;
        }

        _finishing = true;

        try {
          final uid = await account.completeRegistration(
            identity: identity,
            phoneNumber: phone,
            password: password,
            confirmPassword: confirmation,
            credential: credential,
          );

          if (!mounted || cancelled) return;

          final auth = AuthService();

          try {
            final result = await auth.login(
              nationalId: identity.nationalId,
              password: password,
            );

            if (!mounted || cancelled) {
              await auth.signOut();
              return;
            }

            if (result.uid != uid || result.role != 'citizen') {
              await auth.signOut();
              throw const RegistrationAccountException('session_changed');
            }

            roleService.setAuthenticatedUser(
              uid: result.uid,
              role: UserRole.citizen,
            );

            passwordController.clear();
            confirmPasswordController.clear();

            if (!mounted) return;

            final router = GoRouter.of(context);

            Navigator.of(context).popUntil((route) => route.isFirst);

            router.go('/dashboard');
          } catch (_) {
            if (!mounted) return;

            _registrationMessage(
              _t(
                'تم إنشاء الحساب. يرجى تسجيل الدخول.',
                'Account created. Please sign in.',
              ),
            );

            Navigator.of(context).popUntil((route) => route.isFirst);
          }

          endFlow();
        } catch (error) {
          if (mounted && !cancelled) {
            _registrationMessage(_registrationError(error));
          }

          if (!opened) {
            endFlow();
          }
        } finally {
          _finishing = false;
        }
      }

      Future<bool> resend() async {
        if (_finishing || cancelled || !mounted) {
          return false;
        }

        final result = Completer<bool>();

        void resolve(bool value) {
          if (!result.isCompleted) {
            result.complete(value);
          }
        }

        try {
          await otp.resend(
            onCodeSent: () => resolve(true),
            onAutomatic: (credential) {
              resolve(false);
              unawaited(finish(credential));
            },
            onFailure: (code) {
              if (mounted && !cancelled) {
                _registrationMessage(
                  _registrationError(RegistrationOtpException(code)),
                );
              }

              resolve(false);
            },
            onAutoRetrievalTimeout: () => resolve(false),
          );

          return await result.future.timeout(
            const Duration(seconds: 75),
            onTimeout: () => false,
          );
        } catch (error) {
          if (mounted && !cancelled) {
            _registrationMessage(_registrationError(error));
          }

          return false;
        }
      }

      Future<void> openOtp() async {
        if (!mounted || opened || cancelled || _finishing) {
          return;
        }

        opened = true;

        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => OtpVerificationScreen(
              phoneNumber: phone,
              demoMode: false,
              codeWasSent: true,
              onVerify: (code) async {
                try {
                  final credential = otp.manualCredential(code);
                  await finish(credential);
                } catch (error) {
                  if (mounted && !cancelled) {
                    _registrationMessage(_registrationError(error));
                  }
                }
              },
              onResend: resend,
            ),
          ),
        );

        cancelled = true;
        endFlow();
      }

      final sending = otp.send(
        phoneNumber: phone,
        onCodeSent: () => unawaited(openOtp()),
        onAutomatic: (credential) {
          unawaited(finish(credential));
        },
        onFailure: (code) {
          if (mounted && !cancelled) {
            _registrationMessage(
              _registrationError(RegistrationOtpException(code)),
            );
          }

          if (!opened) endFlow();
        },
        onAutoRetrievalTimeout: () {
          if (!opened && !_finishing) {
            _registrationMessage(
              _t(
                'تعذر إرسال رمز التحقق. يرجى المحاولة مرة أخرى.',
                'Unable to send verification code. Please try again.',
              ),
            );
            endFlow();
          }
        },
      );

      // Start the watchdog even if the native phone SDK never returns.
      unawaited(
        sending.catchError((Object error) {
          if (!mounted ||
              cancelled ||
              opened ||
              _finishing ||
              finished.isCompleted) {
            return;
          }
          _registrationMessage(_registrationError(error));
          endFlow();
        }),
      );

      if (!opened && !_finishing && !finished.isCompleted) {
        final timer = Timer(const Duration(seconds: 75), () {
          if (!opened && !_finishing) {
            if (mounted) {
              _registrationMessage(
                _t(
                  'انتهت مهلة الاتصال. يرجى المحاولة مرة أخرى.',
                  'Connection timed out. Please try again.',
                ),
              );
            }
            endFlow();
          }
        });

        await finished.future;

        timer.cancel();
      } else {
        await finished.future;
      }
    } catch (error) {
      if (mounted) {
        _registrationMessage(_registrationError(error));
      }
    } finally {
      activeOtp?.dispose();

      if (identical(_registrationOtp, activeOtp)) {
        _registrationOtp = null;
      }

      if (mounted) {
        setState(() => _registering = false);
      }
    }
  }

  InputDecoration fieldDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFB8BDC6)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: blue, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.red, width: 2),
      ),
    );
  }

  Widget buildField({
    required String label,
    required TextEditingController controller,
    required IconData icon,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
    bool obscureText = false,
    bool readOnly = false,
    VoidCallback? onTap,
    Widget? suffixIcon,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: navy,
            ),
          ),

          const SizedBox(height: 7),

          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            obscureText: obscureText,
            readOnly: readOnly,
            onTap: onTap,
            inputFormatters: inputFormatters,
            autocorrect: false,
            enableSuggestions: !obscureText,
            decoration: fieldDecoration(
              hint: hint,
              icon: icon,
              suffixIcon: suffixIcon,
            ),
            validator: validator,
          ),
        ],
      ),
    );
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
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(
                    left: 14,
                    right: 14,
                    top: 22,
                    bottom: 30,
                  ),
                  child: Column(
                    children: [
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
                        _t('منصة رصد البلدية', 'RASD Municipality Platform'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 25),

                      // White signup card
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
                              Text(
                                _t('إنشاء حساب', 'Create account'),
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
                                  'أنشئ حسابًا جديدًا للمساهمة في رصد المشكلات البلدية في مدينتك',
                                  'Create an account to help report municipal issues in your city.',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.5,
                                  color: Colors.grey,
                                ),
                              ),

                              const SizedBox(height: 25),

                              // 1. First Name
                              buildField(
                                label: _t('الاسم الأول', 'First name'),
                                controller: firstNameController,
                                icon: Icons.person_outline,
                                hint: 'First Name',
                                validator: (value) {
                                  if (value == null || value.trim().isEmpty) {
                                    return _t(
                                      'الرجاء إدخال الاسم الأول',
                                      'Please enter your first name.',
                                    );
                                  }
                                  return null;
                                },
                              ),

                              // 2. Last Name
                              buildField(
                                label: _t('اسم العائلة', 'Last name'),
                                controller: lastNameController,
                                icon: Icons.person_outline,
                                hint: 'Last Name',
                                validator: (value) {
                                  if (value == null || value.trim().isEmpty) {
                                    return _t(
                                      'الرجاء إدخال اسم العائلة',
                                      'Please enter your last name.',
                                    );
                                  }
                                  return null;
                                },
                              ),

                              // 3. Date of Birth
                              buildField(
                                label: _t('تاريخ الميلاد', 'Date of birth'),
                                controller: dobController,
                                icon: Icons.calendar_month_outlined,
                                hint: 'YYYY-MM-DD',
                                readOnly: true,
                                onTap: selectDateOfBirth,
                                validator: (_) {
                                  if (selectedDate == null) {
                                    return _t(
                                      'الرجاء اختيار تاريخ الميلاد',
                                      'Please select your date of birth.',
                                    );
                                  }
                                  return null;
                                },
                              ),

                              // 4. Phone Number
                              buildField(
                                label: _t('رقم الهاتف', 'Phone number'),
                                controller: phoneController,
                                icon: Icons.phone_outlined,
                                hint: '07XXXXXXXX',
                                keyboardType: TextInputType.phone,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                validator: (value) {
                                  if (value == null || value.trim().isEmpty) {
                                    return _t(
                                      'الرجاء إدخال رقم الهاتف',
                                      'Please enter your phone number.',
                                    );
                                  }

                                  if (!RegExp(r'^07[789][0-9]{7}$')
                                      .hasMatch(value.trim())) {
                                    return _t(
                                      'أدخل رقم هاتف أردني صحيحًا من 10 أرقام',
                                      'Enter a valid 10-digit Jordanian phone number.',
                                    );
                                  }

                                  return null;
                                },
                              ),

                              // 5. ID
                              buildField(
                                label: _t('الرقم الوطني', 'National ID'),
                                controller: idController,
                                icon: Icons.badge_outlined,
                                hint: _t(
                                  'الرقم الوطني المكون من 10 أرقام',
                                  '10-digit national ID',
                                ),
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                validator: (value) {
                                  final id = value?.trim() ?? '';

                                  if (id.isEmpty) {
                                    return _t(
                                      'الرجاء إدخال الرقم الوطني',
                                      'Please enter your national ID.',
                                    );
                                  }

                                  if (!RegExp(r'^[0-9]{10}$').hasMatch(id)) {
                                    return _t(
                                      'الرقم الوطني يجب أن يتكون من 10 أرقام بالضبط',
                                      'National ID must contain exactly 10 digits.',
                                    );
                                  }

                                  return null;
                                },
                              ),

                              // 6. Password
                              buildField(
                                label: _t('كلمة المرور', 'Password'),
                                controller: passwordController,
                                icon: Icons.lock_outline,
                                hint: 'Password',
                                obscureText: !isPasswordVisible,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    isPasswordVisible
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      isPasswordVisible = !isPasswordVisible;
                                    });
                                  },
                                ),
                                validator: validatePassword,
                              ),

                              // 7. Confirm Password
                              buildField(
                                label: _t(
                                  'تأكيد كلمة المرور',
                                  'Confirm password',
                                ),
                                controller: confirmPasswordController,
                                icon: Icons.lock_reset_outlined,
                                hint: 'Confirm Password',
                                obscureText: !isConfirmPasswordVisible,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    isConfirmPasswordVisible
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      isConfirmPasswordVisible =
                                          !isConfirmPasswordVisible;
                                    });
                                  },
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

                              const SizedBox(height: 10),

                              // OTP information
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE5F4E5),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.sms_outlined,
                                      color: Color(0xFF245B33),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _t(
                                          'بعد مطابقة بياناتك، أدخل رمز التحقق الخاص برقم هاتفك.',
                                          'After matching your information, enter the verification code for your phone number.',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          height: 1.5,
                                          color: Color(0xFF245B33),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 24),

                              // Create Account button
                              SizedBox(
                                height: 55,
                                child: ElevatedButton(
                                  onPressed: _registering
                                      ? null
                                      : validateSignup,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: blue,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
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

                              const SizedBox(height: 16),

                              // Back to Login
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                },
                                child: Text(
                                  _t(
                                    'لديك حساب بالفعل؟ تسجيل الدخول',
                                    'Already have an account? Sign in',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    color: blue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 30),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
