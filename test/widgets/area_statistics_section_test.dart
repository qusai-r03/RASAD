import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/core/services/employee_home_service.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';

ReportModel makeReport(
  String id,
  String category, {
  String? areaId = 'area-a',
  String? areaName = 'Area A',
  String status = 'pending',
}) {
  return ReportModel(
    reportId: id,
    citizenId: 'test-citizen',
    municipalityId: 'test-municipality',
    areaId: areaId,
    areaName: areaName,
    category: category,
    description: 'Test report $id',
    status: status,
    priority: 'medium',
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime(2026, 11, 28),
  );
}

EmployeeHomeData makeHomeData(List<ReportModel> reports) {
  return EmployeeHomeData(
    municipalityId: 'test-municipality',
    reports: reports,
    pendingCount: reports.where((r) => r.status == 'pending').length,
    inProgressCount: reports.where((r) => r.status == 'in_progress').length,
    resolvedCount: reports.where((r) => r.status == 'resolved').length,
    areaStatistics: EmployeeHomeService.aggregateByArea(reports),
    unassignedAreaCount: reports
        .where((r) => r.areaId == null || r.areaId!.trim().isEmpty)
        .length,
  );
}

void main() {
  group('Area Statistics Category Tests', () {
    test('Finds most frequent category in each area', () {
      final reports = [
        makeReport('r1', 'roads'),
        makeReport('r2', ' ROADS '),
        makeReport('r3', 'waste'),
        makeReport('r4', 'lighting', areaId: 'area-b', areaName: 'Area B'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      final areaA = section.statistics.firstWhere(
        (area) => area.areaId == 'area-a',
      );

      final areaB = section.statistics.firstWhere(
        (area) => area.areaId == 'area-b',
      );

      expect(areaA.reportCount, 3);
      expect(areaA.topCategory, 'roads');
      expect(areaA.topCategoryCount, 2);

      expect(areaB.reportCount, 1);
      expect(areaB.topCategory, 'lighting');
      expect(areaB.topCategoryCount, 1);
    });

    test('Finds most frequent municipality category', () {
      final reports = [
        makeReport('r1', 'roads'),
        makeReport('r2', 'roads'),
        makeReport('r3', 'roads', areaId: 'area-b', areaName: 'Area B'),
        makeReport('r4', 'waste'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'roads');
      expect(section.overallTopCategoryCount, 3);
    });

    test('Handles tied categories', () {
      final reports = [
        makeReport('r1', 'waste'),
        makeReport('r2', 'roads'),
        makeReport('r3', 'waste'),
        makeReport('r4', 'roads'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, contains('roads'));
      expect(section.overallTopCategory, contains('waste'));
      expect(section.overallTopCategoryCount, 2);

      expect(section.statistics.single.topCategory, contains('roads'));
      expect(section.statistics.single.topCategory, contains('waste'));
      expect(section.statistics.single.topCategoryCount, 2);
    });

    test('Handles reports without assigned areas', () {
      final reports = [
        makeReport('r1', 'roads'),
        makeReport('r2', 'waste', areaId: null, areaName: null),
        makeReport('r3', 'waste', areaId: ' ', areaName: null),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.unassignedAreaCount, 2);
      expect(section.statistics.length, 1);
      expect(section.statistics.single.reportCount, 1);
      expect(section.statistics.single.topCategory, 'roads');

      expect(section.overallTopCategory, 'waste');
      expect(section.overallTopCategoryCount, 2);
    });

    test('Separates areas with identical names but different IDs', () {
      final reports = [
        makeReport('r1', 'roads', areaId: 'area-a', areaName: 'Same Area Name'),
        makeReport('r2', 'waste', areaId: 'area-b', areaName: 'Same Area Name'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.statistics.length, 2);

      expect(
        section.statistics.map((area) => area.areaId),
        unorderedEquals(['area-a', 'area-b']),
      );
    });

    test('Handles empty reports and blank categories', () {
      final emptySection = AreaStatisticsSection.fromHomeData(makeHomeData([]));

      expect(emptySection.statistics, isEmpty);
      expect(emptySection.overallTopCategoryCount, 0);
      expect(emptySection.unassignedAreaCount, 0);

      final blankSection = AreaStatisticsSection.fromHomeData(
        makeHomeData([makeReport('r1', ''), makeReport('r2', '   ')]),
      );

      expect(blankSection.overallTopCategoryCount, 0);
      expect(blankSection.statistics.single.topCategoryCount, 0);
      expect(blankSection.statistics.single.reportCount, 2);
    });

    testWidgets('Displays area with highest report count', (tester) async {
      final reports = [
        makeReport('r1', 'roads'),
        makeReport('r2', 'roads'),
        makeReport('r3', 'waste'),
        makeReport('r4', 'lighting', areaId: 'area-b', areaName: 'Area B'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: section)),
        ),
      );

      final topAreaTile = find.widgetWithText(ListTile, 'Area A');

      expect(topAreaTile, findsOneWidget);

      expect(
        find.descendant(of: topAreaTile, matching: find.text('3')),
        findsOneWidget,
      );

      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
}
