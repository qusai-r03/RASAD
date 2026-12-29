import 'dart:convert';
import 'dart:math' as math;

import 'package:city_issue_reporter/features/map/map_screen.dart';
import 'package:city_issue_reporter/features/map/route_check.dart';
import 'package:city_issue_reporter/features/map/route_check_screen.dart';
import 'package:city_issue_reporter/features/map/shared_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const a = LatLng(0, 0), b = LatLng(0, .01);
MapPin pin(String id, double m, [String status = 'pending']) => MapPin.parse({
  'reportId': id,
  'status': status,
  'reviewStatus': 'approved',
  'officialCategory': 'pothole',
  'latitude': m / 6371008.8 * 180 / math.pi,
  'longitude': .005,
})!;

void main() {
  testWidgets('shared map only opens the experiment in opted-in builds', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,

        home: MapScreen(
          viewerId: 'viewer',
          loader: () async => [],
          showTiles: false,
        ),
      ),
    );
    await t.pumpAndSettle();
    final button = find.byTooltip('افحص طريقك قبل الخروج');
    expect(button, routeCheckEnabled ? findsOneWidget : findsNothing);
    if (routeCheckEnabled) {
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.byType(RouteCheckScreen), findsOneWidget);
      final back = find.descendant(
        of: find.byType(RouteCheckScreen),
        matching: find.byType(BackButton),
      );
      expect(back, findsOneWidget);
      await t.tap(back);
      await t.pumpAndSettle();
      expect(find.byType(RouteCheckScreen), findsNothing);
      expect(find.byType(MapScreen), findsOneWidget);
    }
  });
  test('distance to middle, end caps and repeated points', () {
    expect(segmentMetres(const LatLng(0, .005), a, b), closeTo(0, 1e-6));
    expect(segmentMetres(const LatLng(0, .011), a, b), closeTo(111.195, .01));
    expect(segmentMetres(const LatLng(0, -.001), a, b), closeTo(111.195, .01));
    expect(segmentMetres(b, a, a), closeTo(1111.95, .1));
  });
  test('50 metre boundary, deduplication, approval and active statuses', () {
    final results = checkRoutes((
      routes: [
        [a, b, a],
      ],
      pins: [
        pin('a', 49.99),
        pin('a', 49.99),
        pin('b', 50, 'in_progress'),
        pin('c', 50.01),
        pin('d', 1, 'resolved'),
      ],
    ));
    expect(results.single.issues.map((v) => v.pin.id), ['a', 'b']);
    for (final status in ['rejected', 'awaiting_review']) {
      expect(
        MapPin.parse({
          'reportId': 'x',
          'reviewStatus': status,
          'status': 'pending',
          'latitude': 0,
          'longitude': 0,
        }),
        isNull,
      );
    }
  });
  test('alternative counts follow the polyline instead of endpoint chord', () {
    final routes = checkRoutes((
      routes: [
        [a, b],
        [a, const LatLng(.01, .005), b],
      ],
      pins: [pin('a', 0)],
    ));
    expect(routes.first.issues, hasLength(1));
    expect(routes.last.issues, isEmpty);
    expect(routes.last.length, greaterThan(routes.first.length));
  });
  test('invalid plans fail instead of reporting a clear road', () {
    for (final points in [
      [a],
      [a, a],
      [a, const LatLng(91, 0)],
    ]) {
      expect(
        () => checkRoutes((routes: [points], pins: <MapPin>[])),
        throwsFormatException,
      );
    }
  });
  test('routing URL rejects credentials, query strings and insecure hosts', () {
    for (final base in ['', 'http://x', 'https://x?key=one', 'https://a:b@x']) {
      expect(() => routingUri(base, a, b), throwsFormatException);
    }
  });
  test('OSRM uses lon,lat and no credentials, handles a single route or alternative', () async {
    final uri = routingUri(
      'https://routing.invalid/base/',
      const LatLng(32, 35),
      const LatLng(32.1, 35.2),
    );
    expect(
      uri.path,
      '/base/route/v1/driving/35.000000,32.000000;35.200000,32.100000',
    );
    expect(uri.queryParameters['alternatives'], 'true');
    for (final n in [1, 2]) {
      final client = MockClient((req) async {
        expect(req.headers.containsKey('Authorization'), isFalse);
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              for (var i = 0; i < n; i++)
                {
                  'geometry': {
                    'type': 'LineString',
                    'coordinates': [
                      [35, 32],
                      [35.1, 32.05 + i * .01],
                      [35.2, 32.1],
                    ],
                  },
                },
            ],
          }),
          200,
        );
      });
      final paths = await drivingRoutes(client, uri);
      expect(paths, hasLength(n));
      expect(paths.first.first, const LatLng(32, 35));
    }
  });
  test(
    'hosted routing uses only the backend token and two coordinates',
    () async {
      final endpoint = Uri.parse('https://backend.invalid/reports/route-check');
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url, endpoint);
        expect(req.headers['Authorization'], 'Bearer session-token');
        expect(jsonDecode(req.body), {
          'start_latitude': 0.0,
          'start_longitude': 0.0,
          'end_latitude': 0.0,
          'end_longitude': .01,
        });
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    [0, 0],
                    [.01, 0],
                  ],
                },
              },
              {
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    [0, 0],
                    [.005, .01],
                    [.01, 0],
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final paths = await hostedDrivingRoutes(
        client,
        endpoint,
        'session-token',
        a,
        b,
      );
      expect(paths, hasLength(2));
      expect(paths.first, [a, b]);
      client.close();
    },
  );

  test('hosted quota error cannot become a clear route', () async {
    final client = MockClient((_) async => http.Response('{}', 429));
    await expectLater(
      hostedDrivingRoutes(
        client,
        Uri.parse('https://backend.invalid/reports/route-check'),
        'token',
        a,
        b,
      ),
      throwsA(isA<RoutingQuotaException>()),
    );
    client.close();
  });

  test('no route does not fabricate a path', () async {
    for (final body in ['{"code":"NoRoute"}', '{"code":"Ok","routes":[]}']) {
      final client = MockClient((_) async => http.Response(body, 200));
      await expectLater(
        drivingRoutes(client, routingUri('https://routing.invalid', a, b)),
        throwsFormatException,
      );
    }
  });
  Future<void> open(
    WidgetTester t,
    Future<List<MapPin>> Function() load, {
    String url = '',
  }) async {
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,

        home: RouteCheckScreen(
          center: a,
          location: a,
          viewerId: 'viewer',
          loader: load,
          showTiles: false,
          baseUrl: url,
        ),
      ),
    );
    await t.pumpAndSettle();
    if (url.isNotEmpty) {
      await t.tap(find.text('حساب طريق قيادة'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('ابدأ من موقعي'));
    await t.pumpAndSettle();
    final map = t.widget<FlutterMap>(find.byType(FlutterMap));
    map.options.onTap!(const TapPosition(Offset.zero, Offset.zero), b);
    await t.pumpAndSettle();
    await t.tap(find.text('فحص الطريق'));
    if (url.isNotEmpty) {
      // The progress indicator keeps animating behind the consent dialog.
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    } else {
      await t.pumpAndSettle();
    }
  }

  testWidgets('warning and undo clear stale data on narrow layout', (t) async {
    t.view.physicalSize = const Size(340, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await open(t, () async => [pin('a', 30)]);
    expect(find.textContaining('انتبه قبل الخروج'), findsOneWidget);
    await t.tap(find.textContaining('انتبه قبل الخروج'));
    await t.pumpAndSettle();
    expect(find.textContaining('30 م عن المسار'), findsOneWidget);
    await t.tap(find.textContaining('30 م عن المسار'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('تراجع'));
    await t.pumpAndSettle();
    expect(find.textContaining('انتبه قبل الخروج'), findsNothing);
  });
  testWidgets('failed fetch is distinct from zero results and retry works', (
    t,
  ) async {
    var attempts = 0;
    await open(t, () async {
      if (attempts++ == 0) throw StateError('private');
      return [];
    });
    expect(find.textContaining('تعذّر تحديث البلاغات'), findsOneWidget);
    expect(find.textContaining('لا توجد بلاغات'), findsNothing);
    await t.tap(find.text('فحص الطريق'));
    await t.pumpAndSettle();
    expect(find.textContaining('لا توجد بلاغات'), findsOneWidget);
  });
  testWidgets('cancel driving consent before transmitting endpoints', (
    t,
  ) async {
    await open(t, () async => [], url: 'https://routing.invalid');
    expect(find.textContaining('routing.invalid'), findsOneWidget);
    await t.tap(find.text('إلغاء'));
    await t.pumpAndSettle();
    expect(find.text('فحص الطريق'), findsOneWidget);
    expect(find.textContaining('لا توجد بلاغات'), findsNothing);
  });
}
