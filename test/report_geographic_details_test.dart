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
  createdAt: DateTime(2026, 11, 27),
);

Future<void> mount(WidgetTester tester, ReportModel value) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: ReportGeographicDetails(report: value))));

void main() {
  testWidgets('shows stored city and area names', (tester) async {
    await mount(tester, report(cityId: 'amman', cityName: 'Amman',
      areaId: 'jubaiha', areaName: 'Jubaiha'));
    expect(find.text('Amman'), findsOneWidget);
    expect(find.text('Jubaiha'), findsOneWidget);
  });

  testWidgets('uses IDs for display when names are absent', (tester) async {
    await mount(tester, report(cityId: 'amman', areaId: 'jubaiha'));
    expect(find.text('amman'), findsOneWidget);
    expect(find.text('jubaiha'), findsOneWidget);
  });

  testWidgets('city without area remains assigned to city', (tester) async {
    await mount(tester, report(cityId: 'irbid', cityName: 'Irbid'));
    expect(find.text('Irbid'), findsOneWidget);
    expect(find.text('Area not assigned'), findsOneWidget);
  });

  testWidgets('legacy municipality is not shown as city assignment', (tester) async {
    await mount(tester, report(municipalityId: 'legacy-amman'));
    expect(find.text('City not assigned'), findsOneWidget);
    expect(find.text('Area not assigned'), findsOneWidget);
    expect(find.text('legacy-amman'), findsNothing);
  });

  testWidgets('names alone do not imply verified assignment', (tester) async {
    await mount(tester, report(cityName: 'Amman', areaId: 'jubaiha', areaName: 'Jubaiha'));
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
