import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

import 'package:flutter/services.dart';

class OtpVerificationScreen extends StatefulWidget {
  final String phoneNumber;

  // UI testing only.
  final bool demoMode;

  // True only after a real backend confirms OTP was sent.
  final bool codeWasSent;

  // Future Firebase callbacks.
  final Future<void> Function(String code)? onVerify;
  final Future<bool> Function()? onResend;

  // Allows navigation after checking 6 digits in demo mode.
  final VoidCallback? onDemoVerified;

  const OtpVerificationScreen({
    super.key,
    required this.phoneNumber,
    this.demoMode = false,
    this.codeWasSent = false,
    this.onVerify,
    this.onResend,
    this.onDemoVerified,
  });

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  String _t(String arabic, String english) {
    return mounted ? context.bi(arabic, english) : arabic;
  }

  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();

  Timer? _timer;
  DateTime? _timerEnd;

  int _remainingSeconds = 0;

  bool _isVerifying = false;
  bool _isResending = false;

  static const Color navy = Color(0xFF123B5D);
  static const Color blue = Color(0xFF0057C8);

  @override
  void initState() {
    super.initState();

    if (widget.demoMode || widget.codeWasSent) {
      _startTimer();
    }
  }

  // Start 60-second countdown.
  void _startTimer() {
    _timer?.cancel();

    _timerEnd = DateTime.now().add(const Duration(seconds: 60));

    _remainingSeconds = 60;

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final milliseconds = _timerEnd!.difference(DateTime.now()).inMilliseconds;

      final seconds = milliseconds <= 0 ? 0 : (milliseconds + 999) ~/ 1000;

      setState(() {
        _remainingSeconds = seconds;
      });

      if (seconds == 0) {
        timer.cancel();
      }
    });
  }

  String get formattedTime {
    final minutes = _remainingSeconds ~/ 60;
    final seconds = _remainingSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String get maskedPhone {
    final phone = widget.phoneNumber;

    if (phone.length <= 4) {
      return phone;
    }

    return '${'*' * (phone.length - 4)}'
        '${phone.substring(phone.length - 4)}';
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  // Verify OTP.
  Future<void> _verifyOtp() async {
    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) {
      return;
    }

    // Demo mode: checks the number of digits only.
    // Does not verify phone ownership.
    if (widget.demoMode) {
      if (widget.onDemoVerified != null) {
        widget.onDemoVerified!();
      } else {
        _showMessage(
          _t(
            'وضع تجريبي: تم إدخال 6 أرقام، لكن لم يتم التحقق من الرمز عبر Firebase.',
            'Demo mode: Six digits entered, but Firebase verification was not performed.',
          ),
        );
      }
      return;
    }

    if (widget.onVerify == null) {
      _showMessage(
        _t(
          'خدمة التحقق غير مربوطة بعد.',
          'Verification service is not connected yet.',
        ),
      );
      return;
    }

    setState(() {
      _isVerifying = true;
    });

    try {
      await widget.onVerify!(_otpController.text.trim());
    } catch (_) {
      _showMessage(
        _t(
          'تعذر التحقق من الرمز. يرجى المحاولة مرة أخرى.',
          'Unable to verify the code. Please try again.',
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isVerifying = false;
        });
      }
    }
  }

  // Resend OTP.
  Future<void> _resendOtp() async {
    if (_remainingSeconds > 0 || _isResending) {
      return;
    }

    // Demo mode: restart timer without sending SMS.
    if (widget.demoMode) {
      setState(() {
        _otpController.clear();
        _startTimer();
      });

      _showMessage(
        _t(
          'وضع تجريبي: لم يتم إرسال SMS. تمت إعادة تشغيل المؤقت.',
          'Demo mode: No SMS was sent. The timer was restarted.',
        ),
      );
      return;
    }

    if (widget.onResend == null) {
      _showMessage(
        _t(
          'خدمة إعادة الإرسال غير مربوطة بعد.',
          'Resend service is not connected yet.',
        ),
      );
      return;
    }

    setState(() {
      _isResending = true;
    });

    try {
      final wasSent = await widget.onResend!();

      if (!mounted) return;

      if (wasSent) {
        setState(() {
          _otpController.clear();
          _startTimer();
        });
      } else {
        _showMessage(_t('تعذر إرسال رمز جديد.', 'Unable to send a new code.'));
      }
    } catch (_) {
      _showMessage(
        _t(
          'حدث خطأ أثناء طلب رمز جديد.',
          'An error occurred while requesting a new code.',
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isResending = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _otpController.dispose();
    super.dispose();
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
          backgroundColor: navy,
          resizeToAvoidBottomInset: true,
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

              // Background overlay
              Positioned.fill(child: Container(color: const Color(0x26091F38))),

              SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 25),
                  child: Column(
                    children: [
                      const SizedBox(height: 25),

                      // RASD logo
                      SizedBox(
                        width: 245,
                        height: 175,
                        child: Image.asset(
                          'assets/images/rasd_logo_blue.png',
                          fit: BoxFit.contain,
                        ),
                      ),

                      const SizedBox(height: 8),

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

                      // White card
                      Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxWidth: 450),
                        margin: const EdgeInsets.symmetric(horizontal: 14),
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
                                Icons.verified_user_outlined,
                                color: blue,
                                size: 55,
                              ),

                              const SizedBox(height: 15),

                              Text(
                                _t(
                                  'التحقق من رقم الهاتف',
                                  'Phone verification',
                                ),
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
                                  'أدخل رمز التحقق المكوّن من 6 أرقام\nلرقم الهاتف $maskedPhone',
                                  'Enter the 6-digit verification code\nfor phone number $maskedPhone',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 14,
                                  height: 1.6,
                                ),
                              ),

                              if (widget.demoMode) ...[
                                const SizedBox(height: 12),
                                Text(
                                  _t(
                                    'وضع تجريبي: لم يتم إرسال رسالة SMS.',
                                    'Demo mode: No SMS was sent.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.deepOrange,
                                    fontSize: 12,
                                  ),
                                ),
                              ],

                              const SizedBox(height: 25),

                              // OTP field
                              TextFormField(
                                controller: _otpController,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                maxLength: 6,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: const TextStyle(
                                  fontSize: 24,
                                  letterSpacing: 8,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  hintText: '------',
                                  counterText: '',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(
                                      color: blue,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                validator: (value) {
                                  if (value == null ||
                                      !RegExp(r'^[0-9]{6}$').hasMatch(value)) {
                                    return _t(
                                      'الرجاء إدخال رمز مكوّن من 6 أرقام',
                                      'Enter a 6-digit verification code.',
                                    );
                                  }
                                  return null;
                                },
                              ),

                              const SizedBox(height: 25),

                              Text(
                                _t(
                                  'يمكنك طلب رمز جديد بعد',
                                  'You can request a new code after',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: navy,
                                  fontSize: 15,
                                ),
                              ),

                              const SizedBox(height: 10),

                              // Timer
                              Text(
                                formattedTime,
                                textAlign: TextAlign.center,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  color: _remainingSeconds > 0
                                      ? blue
                                      : Colors.green,
                                  fontSize: 36,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),

                              const SizedBox(height: 18),

                              // Resend button
                              TextButton(
                                onPressed:
                                    _remainingSeconds == 0 && !_isResending
                                    ? _resendOtp
                                    : null,
                                child: Text(
                                  _isResending
                                      ? _t(
                                          'جارٍ طلب الرمز...',
                                          'Requesting code...',
                                        )
                                      : _t('إعادة إرسال الرمز', 'Resend code'),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),

                              const SizedBox(height: 25),

                              // Verify button
                              SizedBox(
                                height: 55,
                                child: ElevatedButton(
                                  onPressed: _isVerifying ? null : _verifyOtp,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: blue,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  child: Text(
                                    _isVerifying
                                        ? _t('جارٍ التحقق...', 'Verifying...')
                                        : _t('التحقق من الرمز', 'Verify code'),
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 14),

                              // Back button
                              TextButton(
                                onPressed: () {
                                  Navigator.of(context).maybePop();
                                },
                                child: Text(
                                  _t('العودة', 'Back'),
                                  style: const TextStyle(
                                    color: blue,
                                    fontSize: 15,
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
