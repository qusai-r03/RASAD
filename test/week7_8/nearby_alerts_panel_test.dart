import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/features/home/widgets/nearby_alerts_panel.dart';

void main() {
  Widget buildPanel({
    bool isArabic = false,
    bool isLoading = false,
    bool hasError = false,
    VoidCallback? onSavedPlaces,
    VoidCallback? onNotifications,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: NearbyAlertsPanel(
            savedPlacesCount: 2,
            unreadCount: 1,
            isArabic: isArabic,
            isLoading: isLoading,
            hasError: hasError,
            onOpenSavedPlaces: onSavedPlaces ?? () {},
            onOpenNotifications: onNotifications ?? () {},
            onOpenAlert: (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('Displays saved places and notifications in English', (
    tester,
  ) async {
    await tester.pumpWidget(buildPanel());

    expect(find.text('Places and alerts'), findsOneWidget);
    expect(find.text('Saved places'), findsOneWidget);
    expect(find.text('2 of 3 places'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('1 unread notifications'), findsOneWidget);
  });

  testWidgets('Displays Arabic labels and RTL direction', (tester) async {
    await tester.pumpWidget(buildPanel(isArabic: true));

    expect(find.text('الأماكن والتنبيهات'), findsOneWidget);
    expect(find.text('الأماكن المحفوظة'), findsOneWidget);
    expect(find.text('الإشعارات'), findsOneWidget);

    final context = tester.element(find.text('الأماكن المحفوظة'));

    expect(Directionality.of(context), TextDirection.rtl);
  });

  testWidgets('Displays empty nearby alerts state', (tester) async {
    await tester.pumpWidget(buildPanel());

    expect(find.text('No nearby alerts at the moment'), findsOneWidget);
  });

  testWidgets('Displays loading indicator', (tester) async {
    await tester.pumpWidget(buildPanel(isLoading: true));

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('Displays loading error', (tester) async {
    await tester.pumpWidget(buildPanel(hasError: true));

    expect(find.text('Unable to load nearby alerts'), findsOneWidget);
  });

  testWidgets('Saved places and notification shortcuts work', (tester) async {
    int savedPlacesOpened = 0;
    int notificationsOpened = 0;

    await tester.pumpWidget(
      buildPanel(
        onSavedPlaces: () => savedPlacesOpened++,
        onNotifications: () => notificationsOpened++,
      ),
    );

    await tester.tap(find.text('Saved places'));
    await tester.pump();

    await tester.tap(find.text('Notifications'));
    await tester.pump();

    expect(savedPlacesOpened, 1);
    expect(notificationsOpened, 1);
  });
}
