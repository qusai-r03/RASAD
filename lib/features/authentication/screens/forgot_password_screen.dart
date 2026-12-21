import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/password_recovery_service.dart';
import 'otp_verification_screen.dart';
import 'reset_password_screen.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final phoneController = TextEditingController();

  static const navy = Color(0xFF123B5D);
  static const blue = Color(0xFF0057C8);

  @override
  void dispose() {
    _recovery?.dispose();
    _recovery = null;
    phoneController.dispose();
    super.dispose();
  }

  PasswordRecoveryService? _recovery;
  bool _sending = false;

  Future<void> continueToOtp() async {
    FocusScope.of(context).unfocus();
    if (_sending || !_formKey.currentState!.validate()) return;
    setState(() => _sending = true);
    final phone = phoneController.text.trim();
    try {
      final recovery = PasswordRecoveryService.hosted();
      _recovery = recovery;
      if (!await recovery.send(phone)) throw StateError('SMS unavailable');
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final verified = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (otpContext) => OtpVerificationScreen(
            phoneNumber: phone,
            codeWasSent: true,
            onResend: () => recovery.send(phone),
            onVerify: (code) async {
              await recovery.verify(code);
              if (otpContext.mounted && ModalRoute.of(otpContext)?.isCurrent == true) {
                Navigator.pop(otpContext, true);
              }
            },
          ),
        ),
      );
      if (verified != true || !mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => ResetPasswordScreen(onReset: recovery.reset)),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إرسال الرمز. تحقق من الرقم وحاول مرة أخرى.')),
        );
      }
    } finally {
      _recovery?.dispose();
      _recovery = null;
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: navy,
        body: Stack(
          fit: StackFit.expand,
          children: [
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
            Positioned.fill(
              child: Container(
                color: const Color(0x26091F38),
              ),
            ),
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
                    const Text(
                      'منصة رصد البلدية',
                      style: TextStyle(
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
                          crossAxisAlignment:
                              CrossAxisAlignment.stretch,
                          children: [
                            const Icon(
                              Icons.lock_reset,
                              color: blue,
                              size: 55,
                            ),
                            const SizedBox(height: 15),
                            const Text(
                              'نسيت كلمة المرور؟',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: navy,
                                fontSize: 27,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'أدخل رقم هاتفك المسجل للانتقال إلى صفحة التحقق',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 14,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 25),
                            const Text(
                              'رقم الهاتف',
                              style: TextStyle(
                                color: navy,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: phoneController,
                              keyboardType: TextInputType.phone,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(10),
                              ],
                              decoration: InputDecoration(
                                hintText: '07XXXXXXXX',
                                prefixIcon:
                                    const Icon(Icons.phone_outlined),
                                border: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(14),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(14),
                                  borderSide: const BorderSide(
                                    color: blue,
                                    width: 2,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'الرجاء إدخال رقم الهاتف';
                                }
                                if (!RegExp(r'^07[789][0-9]{7}$')
                                    .hasMatch(value)) {
                                  return 'أدخل رقم هاتف أردني صحيحًا';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 20),
                            const Text(
                              'استخدم رقم الهاتف الموثّق المرتبط بحسابك.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.deepOrange,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 20),
                            SizedBox(
                              height: 55,
                              child: ElevatedButton(
                                onPressed: _sending ? null : continueToOtp,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: blue,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius:
                                        BorderRadius.circular(14),
                                  ),
                                ),
                                child: const Text(
                                  'متابعة',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: () {
                                Navigator.pop(context);
                              },
                              child: const Text(
                                'العودة إلى تسجيل الدخول',
                                style: TextStyle(color: blue),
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
