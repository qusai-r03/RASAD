import 'package:city_issue_reporter/core/services/citizen_home_service.dart';
import 'package:city_issue_reporter/core/services/city_employee_home_service.dart'
    as city;
import 'package:city_issue_reporter/features/home/citizen_home_screen.dart';
import 'package:city_issue_reporter/features/home/city_employee_home_screen.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';
import 'package:city_issue_reporter/features/home/widgets/home_layout.dart';
import 'package:city_issue_reporter/features/map/route_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'services/employee_home_integration_test.dart' as fixture;

void main() {
  void screenSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  GoRouter routerFor(Widget home) => GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      for (final path in [
        '/map',
        '/route-check',
        '/reports',
        '/profile',
        '/add-report',
        '/submit-report',
        '/employee/correction-requests',
      ])
        GoRoute(
          path: path,
          builder: (_, _) => Scaffold(body: Text(path)),
        ),
      GoRoute(
        path: '/reports/:id',
        builder: (_, state) => Scaffold(body: Text(state.uri.path)),
      ),
    ],
  );

  for (final size in [const Size(320, 700), const Size(1365, 768)]) {
    testWidgets('citizen dashboard fits ${size.width} and opens map', (
      tester,
    ) async {
      screenSize(tester, size);
      final data = CitizenHomeData(
        reports: [fixture.makeReport('r1', 'a', 'resolved', 1)],
        pendingCount: 2,
        inProgressCount: 1,
        resolvedCount: 1,
      );
      final router = routerFor(CitizenHomeScreen(homeData: Future.value(data)));
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('تقديم بلاغ جديد'), findsOneWidget);
      expect(find.text('ملخص شكاواي'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final map = find.text('عرض على الخريطة');
      await tester.scrollUntilVisible(map, 250);
      await tester.pumpAndSettle();
      await tester.tap(map);
      await tester.pumpAndSettle();
      expect(find.text('/map'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'employee dashboard fits ${size.width} and expands statistics',
      (tester) async {
        screenSize(tester, size);
        final data = city.EmployeeHomeData(
          cityId: 'irbid',
          cityName: 'إربد',
          reports: [fixture.makeReport('r1', 'a', 'resolved', 1)],
          awaitingReviewCount: 0,
          pendingCount: 0,
          inProgressCount: 0,
          resolvedCount: 1,
          rejectedCount: 0,
          areaStatistics: const [
            city.AreaReportStats(
              areaId: 'a',
              areaName: 'منطقة تجريبية',
              totalCount: 1,
              approvedCount: 1,
              awaitingReviewCount: 0,
              pendingCount: 0,
              inProgressCount: 0,
              resolvedCount: 1,
              rejectedCount: 0,
            ),
          ],
        );
        final router = routerFor(
          CityEmployeeHomeScreen(homeData: Future.value(data)),
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('لوحة موظف مدينة: إربد'), findsOneWidget);
        expect(find.byType(HomeStat), findsNWidgets(6));
        expect(tester.takeException(), isNull);
        final expand = find.text('إحصائيات المناطق');
        await tester.scrollUntilVisible(expand, 250);
        await tester.pumpAndSettle();
        expect(find.text('إحصائيات البلاغات حسب المنطقة'), findsNothing);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        expect(find.byType(AreaStatisticsSection), findsOneWidget);
        expect(find.text('إحصائيات البلاغات حسب المنطقة'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('citizen route shortcut respects its feature flag', (
    tester,
  ) async {
    screenSize(tester, const Size(800, 850));
    const data = CitizenHomeData(
      reports: [],
      pendingCount: 0,
      inProgressCount: 0,
      resolvedCount: 0,
    );
    final router = routerFor(CitizenHomeScreen(homeData: Future.value(data)));
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    final route = find.text('فحص الطريق');
    await tester.scrollUntilVisible(route, 200);
    await tester.ensureVisible(route);
    await tester.pumpAndSettle();

    expect(route.hitTestable(), findsOneWidget);
    await tester.tap(route.hitTestable());
    await tester.pumpAndSettle();
    if (routeCheckEnabled) {
      expect(find.text('/route-check'), findsOneWidget);
    } else {
      expect(find.text('قريباً'), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });
}
