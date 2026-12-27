import 'package:city_issue_reporter/core/services/citizen_home_service.dart';
import 'package:city_issue_reporter/features/home/citizen_home_screen.dart';
import 'package:city_issue_reporter/features/map/route_check.dart';
import 'package:city_issue_reporter/features/map/route_check_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('citizen dashboard route shortcut respects experiment flag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final homeData = Future.value(
      const CitizenHomeData(
        reports: [],
        pendingCount: 0,
        inProgressCount: 0,
        resolvedCount: 0,
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => CitizenHomeScreen(homeData: homeData),
        ),
        GoRoute(
          path: '/route-check',
          builder: (_, _) => RouteCheckScreen(
            center: const LatLng(32.5525, 35.8493),
            viewerId: 'test-citizen',
            loader: () async => [],
            showTiles: false,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();

    final shortcut = find.text('فحص الطريق');
    await tester.scrollUntilVisible(shortcut, 150);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();

    if (routeCheckEnabled) {
      expect(find.byType(RouteCheckScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(CitizenHomeScreen), findsOneWidget);
    } else {
      expect(find.byType(RouteCheckScreen), findsNothing);
      expect(find.byType(CitizenHomeScreen), findsOneWidget);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
  });
}
