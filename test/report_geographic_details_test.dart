import 'package:city_issue_reporter/features/complaints/widgets/report_geographic_details.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ReportModel report({
  String? cityId,
  String? cityName,
  String? areaId,
  String? areaName,
  String? municipalityId,
  double? officialLatitude,
  double? officialLongitude,
  String? officialAreaId,
  String? officialAreaName,
}) => ReportModel(
  reportId: 'TEST-001',
  citizenId: 'citizenA',
  municipalityId: municipalityId,
  cityId: cityId,
  cityName: cityName,
  areaId: areaId,
  areaName: areaName,
  category: 'pothole',
  description: 'Test report',
  status: 'pending',
  priority: 'medium',
  latitude: 31.95,
  longitude: 35.91,
  officialLatitude: officialLatitude,
  officialLongitude: officialLongitude,
  officialAreaId: officialAreaId,
  officialAreaName: officialAreaName,
  createdAt: DateTime(2026, 11, 27),
);

Future<void> mount(WidgetTester tester, ReportModel value) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ReportGeographicDetails(report: value),
      ),
    ),
  ),
);

void main() {
  testWidgets('shows original and official GPS separately', (tester) async {
    await mount(
      tester,
      report(
        cityId: 'amman',
        areaId: 'old',
        officialLatitude: 31.97,
        officialLongitude: 35.94,
        officialAreaId: 'new',
        officialAreaName: 'New area',
      ),
    );
    expect(find.text('Original GPS'), findsOneWidget);
    expect(find.text('Official GPS'), findsOneWidget);
    expect(find.text('31.95'), findsOneWidget);
    expect(find.text('31.97'), findsOneWidget);
    expect(find.text('35.91'), findsOneWidget);
    expect(find.text('35.94'), findsOneWidget);
    expect(find.text('New area'), findsOneWidget);
  });

  testWidgets('unknown corrected area does not inherit original area', (
    tester,
  ) async {
    await mount(
      tester,
      report(
        cityId: 'amman',
        areaId: 'old',
        officialLatitude: 31.97,
        officialLongitude: 35.94,
      ),
    );
    expect(find.text('Corrected area not assigned'), findsOneWidget);
    expect(find.text('Original area:'), findsOneWidget);
  });

  testWidgets('incomplete correction is not presented as official GPS', (
    tester,
  ) async {
    await mount(tester, report(cityId: 'amman', officialLatitude: 31.97));
    expect(find.text('Official GPS'), findsNothing);
    expect(find.text('Original GPS'), findsOneWidget);
  });

  testWidgets('shows stored city and area names', (tester) async {
    await mount(
      tester,
      report(
        cityId: 'amman',
        cityName: 'Amman',
        areaId: 'jubaiha',
        areaName: 'Jubaiha',
      ),
    );
    expect(find.text('Amman'), findsOneWidget);
    expect(find.text('Jubaiha'), findsOneWidget);
  });

  testWidgets('uses IDs for display when names are absent', (tester) async {
    await mount(tester, report(cityId: 'amman', areaId: 'jubaiha'));
    expect(find.text('Amman'), findsOneWidget);
    expect(find.text('jubaiha'), findsOneWidget);
  });

  testWidgets('city without area remains assigned to city', (tester) async {
    await mount(tester, report(cityId: 'irbid', cityName: 'Irbid'));
    expect(find.text('Irbid'), findsOneWidget);
    expect(find.text('Area not assigned'), findsOneWidget);
  });

  testWidgets('legacy municipality is not shown as city assignment', (
    tester,
  ) async {
    await mount(tester, report(municipalityId: 'legacy-amman'));
    expect(find.text('City not assigned'), findsOneWidget);
    expect(find.text('Area not assigned'), findsOneWidget);
    expect(find.text('legacy-amman'), findsNothing);
  });

  testWidgets('names alone do not imply verified assignment', (tester) async {
    await mount(
      tester,
      report(cityName: 'Amman', areaId: 'jubaiha', areaName: 'Jubaiha'),
    );
    expect(find.text('City not assigned'), findsOneWidget);
    expect(find.text('Area not assigned'), findsOneWidget);
    expect(find.text('Amman'), findsNothing);
    expect(find.text('Jubaiha'), findsNothing);
  });

  testWidgets('original GPS stays visible and read only', (tester) async {
    await mount(tester, report(cityId: 'amman'));
    expect(find.text('Original GPS'), findsOneWidget);
    expect(find.text('31.95'), findsOneWidget);
    expect(find.text('35.91'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
