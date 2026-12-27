import 'package:flutter_localizations/flutter_localizations.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/features/authentication/screens/signup_screen.dart';
import 'package:city_issue_reporter/features/authentication/screens/otp_verification_screen.dart';

void main() {
  Future<void> openScreen(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: screen,
      ),
    );

    await tester.pumpAndSettle();
  }

  Future<void> openSignup(WidgetTester tester) async {
    await openScreen(tester, const SignupScreen());
  }

  Future<void> pressMainButton(WidgetTester tester) async {
    final button = find.byType(ElevatedButton);

    expect(button, findsOneWidget);

    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
  }

  Future<void> enterField(WidgetTester tester, int index, String value) async {
    final field = find.byType(TextFormField).at(index);

    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, value);
    await tester.pump();
  }

  group('Citizen signup screen', () {
    testWidgets('Screen opens correctly', (tester) async {
      await openSignup(tester);

      expect(find.byType(SignupScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Seven registration fields', (tester) async {
      await openSignup(tester);

      expect(find.byType(TextFormField), findsNWidgets(7));
    });

    testWidgets('First and last name fields present', (tester) async {
      await openSignup(tester);

      expect(find.text('الاسم الأول'), findsWidgets);
      expect(find.text('اسم العائلة'), findsWidgets);
    });

    testWidgets('Date of birth present', (tester) async {
      await openSignup(tester);

      expect(find.text('تاريخ الميلاد'), findsWidgets);
    });

    testWidgets('Phone field present', (tester) async {
      await openSignup(tester);

      expect(find.text('رقم الهاتف'), findsWidgets);
    });

    testWidgets('National ID field correctly named', (tester) async {
      await openSignup(tester);

      expect(find.text('الرقم الوطني'), findsWidgets);
      expect(find.text('رقم الحساب (ID)'), findsNothing);
    });

    testWidgets('No username field', (tester) async {
      await openSignup(tester);

      expect(find.text('اسم المستخدم'), findsNothing);
      expect(find.text('Username'), findsNothing);
    });

    testWidgets('No employee ID field', (tester) async {
      await openSignup(tester);

      expect(find.text('الرقم الوظيفي'), findsNothing);
      expect(find.text('Employee ID'), findsNothing);
    });

    testWidgets('No role selection controls', (tester) async {
      await openSignup(tester);

      expect(find.text('موظف'), findsNothing);
      expect(find.text('مواطن'), findsNothing);
      expect(find.text('مدير'), findsNothing);
    });

    testWidgets('No gender field', (tester) async {
      await openSignup(tester);

      expect(find.text('الجنس'), findsNothing);
    });

    testWidgets('Password and confirmation fields present', (tester) async {
      await openSignup(tester);

      expect(find.text('كلمة المرور'), findsWidgets);
      expect(find.text('تأكيد كلمة المرور'), findsWidgets);
    });

    testWidgets('Both passwords hidden by default', (tester) async {
      await openSignup(tester);

      final fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .toList();

      expect(fields[5].obscureText, isTrue);
      expect(fields[6].obscureText, isTrue);
    });

    testWidgets('Empty signup blocked', (tester) async {
      await openSignup(tester);

      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.byType(SignupScreen), findsOneWidget);
      expect(find.byType(OtpVerificationScreen), findsNothing);
      expect(find.text('الرجاء إدخال الاسم الأول'), findsWidgets);
    });

    testWidgets('Missing birth date rejected', (tester) async {
      await openSignup(tester);

      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.text('الرجاء اختيار تاريخ الميلاد'), findsWidgets);
    });

    testWidgets('Short national ID rejected', (tester) async {
      await openSignup(tester);

      await enterField(tester, 4, '12345');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('10 أرقام بالضبط'), findsWidgets);

      expect(find.byType(OtpVerificationScreen), findsNothing);
    });

    testWidgets('Invalid Jordanian phone rejected', (tester) async {
      await openSignup(tester);

      await enterField(tester, 3, '0711234567');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('رقم هاتف أردني'), findsWidgets);
    });

    testWidgets('Short password rejected', (tester) async {
      await openSignup(tester);

      await enterField(tester, 5, 'Ab1!');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('8 أحرف'), findsWidgets);
    });

    testWidgets('Password mismatch rejected', (tester) async {
      await openSignup(tester);

      await enterField(tester, 5, 'Example123!');
      await enterField(tester, 6, 'Different123!');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.text('كلمتا المرور غير متطابقتين'), findsWidgets);
    });

    testWidgets('Password without number rejected', (tester) async {
      await openSignup(tester);

      await enterField(tester, 5, 'ExamplePassword!');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('رقم واحد'), findsWidgets);
    });

    testWidgets('Password without special character rejected', (tester) async {
      await openSignup(tester);

      await enterField(tester, 5, 'Example123');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('رمز خاص'), findsWidgets);
    });
  });

  group('OTP verification screen', () {
    const phone = '+962790000000';

    testWidgets('OTP screen opens', (tester) async {
      await openScreen(tester, const OtpVerificationScreen(phoneNumber: phone));

      expect(find.byType(OtpVerificationScreen), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
    });

    testWidgets('OTP screen defaults to real verification', (tester) async {
      await openScreen(tester, const OtpVerificationScreen(phoneNumber: phone));

      final screen = tester.widget<OtpVerificationScreen>(
        find.byType(OtpVerificationScreen),
      );

      expect(screen.demoMode, isFalse);
    });

    testWidgets('Phone number masked', (tester) async {
      await openScreen(tester, const OtpVerificationScreen(phoneNumber: phone));

      expect(find.textContaining(phone), findsNothing);
      expect(find.textContaining('0000'), findsWidgets);
    });

    testWidgets('Empty OTP blocked', (tester) async {
      int calls = 0;

      await openScreen(
        tester,
        OtpVerificationScreen(
          phoneNumber: phone,
          onVerify: (_) async {
            calls++;
          },
        ),
      );

      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(calls, 0);
    });

    testWidgets('Five digit OTP blocked', (tester) async {
      int calls = 0;

      await openScreen(
        tester,
        OtpVerificationScreen(
          phoneNumber: phone,
          onVerify: (_) async {
            calls++;
          },
        ),
      );

      await enterField(tester, 0, '12345');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(calls, 0);
    });

    testWidgets('Six digit OTP reaches verification callback', (tester) async {
      String? received;

      await openScreen(
        tester,
        OtpVerificationScreen(
          phoneNumber: phone,
          onVerify: (code) async {
            received = code;
          },
        ),
      );

      await enterField(tester, 0, '123456');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(received, '123456');
    });

    testWidgets('OTP leading zero preserved', (tester) async {
      String? received;

      await openScreen(
        tester,
        OtpVerificationScreen(
          phoneNumber: phone,
          onVerify: (code) async {
            received = code;
          },
        ),
      );

      await enterField(tester, 0, '012345');
      await pressMainButton(tester);
      await tester.pumpAndSettle();

      expect(received, '012345');
    });

    testWidgets('Duplicate OTP verification blocked', (tester) async {
      final pending = Completer<void>();
      int calls = 0;

      await openScreen(
        tester,
        OtpVerificationScreen(
          phoneNumber: phone,
          onVerify: (_) async {
            calls++;
            await pending.future;
          },
        ),
      );

      await enterField(tester, 0, '123456');
      await pressMainButton(tester);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      expect(button.onPressed, isNull);
      expect(calls, 1);

      pending.complete();

      await tester.pumpAndSettle();
    });

    testWidgets('Failed OTP does not navigate away', (tester) async {
      await openScreen(
        tester,
        OtpVerificationScreen(
          phoneNumber: phone,
          onVerify: (_) async {
            throw Exception('Verification rejected');
          },
        ),
      );

      await enterField(tester, 0, '123456');
      await pressMainButton(tester);
      await tester.pump();

      expect(find.byType(OtpVerificationScreen), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('Missing callback cannot approve OTP', (tester) async {
      await openScreen(
        tester,
        const OtpVerificationScreen(phoneNumber: phone, demoMode: false),
      );

      await enterField(tester, 0, '123456');
      await pressMainButton(tester);
      await tester.pump();

      expect(find.byType(OtpVerificationScreen), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('OTP countdown starts after code sent', (tester) async {
      await openScreen(
        tester,
        const OtpVerificationScreen(phoneNumber: phone, codeWasSent: true),
      );

      final buttons = tester
          .widgetList<TextButton>(find.byType(TextButton))
          .toList();

      expect(buttons.any((button) => button.onPressed == null), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('OTP timer disposed safely', (tester) async {
      await openScreen(
        tester,
        const OtpVerificationScreen(phoneNumber: phone, codeWasSent: true),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 65));

      expect(tester.takeException(), isNull);
    });
  });
}
