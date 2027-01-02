import 'package:city_issue_reporter/features/map/explore_reports.dart';
import 'package:city_issue_reporter/features/map/shared_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const amman = LatLng(31.95, 35.91), irbid = LatLng(32.55, 35.85);
  MapPin pin(String id, String city, LatLng point) => MapPin.parse({
    'reportId': id,
    'cityName': city,
    'latitude': point.latitude,
    'longitude': point.longitude,
    'status': 'pending',
    'officialCategory': 'pothole',
    'reviewStatus': 'approved',
  })!;
  final pins = [pin('north', 'Irbid', irbid), pin('south', 'عمّان', amman)];
  test(
    'search matches Arabic and English city names without mixing cities',
    () {
      for (final query in ['عمان', 'Amman', 'AMMAN']) {
        expect(
          pins.where((p) => p.matches({'pending'}, {}, query)).single.id,
          'south',
        );
      }
      expect(pins.first.matches({'pending'}, {}, 'اربد'), isTrue);
    },
  );
  testWidgets(
    'moving to Amman reverses distance order and still permits searching Irbid',
    (t) async {
      var here = irbid;
      await t.pumpWidget(
        MaterialApp(
          home: ExploreReports(
            viewerId: 'viewer',
            loader: () async => pins,
            locate: () async => here,
            cityFor: (p) async => p == irbid ? 'Irbid' : 'Amman',
          ),
        ),
      );
      await t.pumpAndSettle();
      String first() =>
          (t.widget<ListTile>(find.byType(ListTile).first).key!
                  as ValueKey<String>)
              .value;
      expect(first(), 'north');
      here = amman;
      await t.tap(find.byTooltip('Refresh'));
      await t.pumpAndSettle();
      expect(first(), 'south');
      expect(find.text('Amman · Nearest first'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'إربد');
      await t.pumpAndSettle();
      expect(first(), 'north');
      expect(find.byType(ListTile), findsOneWidget);
    },
  );
  testWidgets('no GPS still shows both cities', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: ExploreReports(
          viewerId: 'viewer',
          loader: () async => pins,
          locate: () async => null,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(2));
    await t.enterText(find.byType(TextField), 'Amman');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('south')), findsOneWidget);
    expect(find.byKey(const ValueKey('north')), findsNothing);
  });
}
