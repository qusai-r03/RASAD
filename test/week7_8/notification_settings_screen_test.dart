import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:city_issue_reporter/features/notifications/screens/notification_settings_screen.dart';

void main() {
  const reportKey = Key('report-update-setting');
  const nearbyKey = Key('nearby-alert-setting');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> openSettings(
    WidgetTester tester, {
    String citizenId = 'citizen1',
    String language = 'en',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: NotificationSettingsScreen(
          key: ValueKey(citizenId),
          citizenId: citizenId,
        ),
      ),
    );

    await tester.pumpAndSettle();
  }

  bool switchValue(WidgetTester tester, Key key) {
    return tester.widget<SwitchListTile>(find.byKey(key)).value;
  }

  testWidgets('Both notification settings are available', (tester) async {
    await openSettings(tester);

    expect(find.text('Notification settings'), findsOneWidget);
    expect(find.byKey(reportKey), findsOneWidget);
    expect(find.byKey(nearbyKey), findsOneWidget);
    expect(switchValue(tester, reportKey), isTrue);
    expect(switchValue(tester, nearbyKey), isTrue);
  });

  testWidgets('Report update preference is saved', (tester) async {
    await openSettings(tester);

    await tester.tap(find.byKey(reportKey));
    await tester.pumpAndSettle();

    expect(switchValue(tester, reportKey), isFalse);

    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getBool('notifications.citizen1.report_updates'), isFalse);
  });

  testWidgets('Nearby preference survives reopening', (tester) async {
    await openSettings(tester);

    await tester.tap(find.byKey(nearbyKey));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await openSettings(tester);

    expect(switchValue(tester, nearbyKey), isFalse);
    expect(switchValue(tester, reportKey), isTrue);
  });

  testWidgets('Preferences are isolated per citizen', (tester) async {
    await openSettings(tester, citizenId: 'citizen1');

    await tester.tap(find.byKey(reportKey));
    await tester.pumpAndSettle();

    await openSettings(tester, citizenId: 'citizen2');

    expect(switchValue(tester, reportKey), isTrue);

    await openSettings(tester, citizenId: 'citizen1');

    expect(switchValue(tester, reportKey), isFalse);
  });

  testWidgets('Notification settings support Arabic', (tester) async {
    await openSettings(tester, language: 'ar');

    expect(find.text('إعدادات الإشعارات'), findsOneWidget);
    expect(find.text('تحديثات بلاغاتي'), findsOneWidget);
    expect(find.text('تنبيهات الأماكن المحفوظة'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });
}
