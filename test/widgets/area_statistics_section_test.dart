import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';

ReportModel makeReport(
  String id,
  String? officialCategory, {
  String? areaId = 'area-a',
  String? areaName = 'Area A',
  String status = 'pending',
  String? reviewStatus = 'approved',
  String category = 'garbage',
  String? aiPredictedCategory = 'street_light',
  String? citizenSelectedCategory = 'water_leak',
}) {
  return ReportModel(
    reportId: id,
    citizenId: 'test-citizen',
    cityId: 'amman',
    cityName: 'Amman',
    areaId: areaId,
    areaName: areaName,
    category: category,
    officialCategory: officialCategory,
    aiPredictedCategory: aiPredictedCategory,
    citizenSelectedCategory: citizenSelectedCategory,
    reviewStatus: reviewStatus,
    description: 'Test report $id',
    status: status,
    priority: 'medium',
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime(2026, 11, 28),
  );
}

EmployeeHomeData makeHomeData(List<ReportModel> reports) {
  final approved = reports.where((r) => r.reviewStatus == 'approved');

  return EmployeeHomeData(
    cityId: 'amman',
    cityName: 'Amman',
    reports: reports,

    awaitingReviewCount: reports.where((r) {
      final review = r.reviewStatus?.trim() ?? '';

      return review.isEmpty ||
          review == 'pending' ||
          review == 'awaiting_review';
    }).length,

    pendingCount: approved.where((r) => r.status == 'pending').length,

    inProgressCount: approved.where((r) => r.status == 'in_progress').length,

    resolvedCount: approved.where((r) => r.status == 'resolved').length,

    rejectedCount: reports.where((r) => r.reviewStatus == 'rejected').length,

    areaStatistics: EmployeeHomeService.aggregateByArea(reports),

    unassignedAreaCount: reports.where((r) {
      return r.areaId == null || r.areaId!.trim().isEmpty;
    }).length,
  );
}

void main() {
  group('Area Statistics Official Category Tests', () {
    // T01
    test('Finds most frequent official category in each area', () {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'pothole'),
        makeReport('r3', 'garbage'),
        makeReport('r4', 'street_light', areaId: 'area-b', areaName: 'Area B'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      final areaA = section.statistics.firstWhere(
        (area) => area.areaId == 'area-a',
      );

      final areaB = section.statistics.firstWhere(
        (area) => area.areaId == 'area-b',
      );

      expect(areaA.reportCount, 3);
      expect(areaA.topCategory, 'حفر الطرق');
      expect(areaA.topCategoryCount, 2);

      expect(areaB.reportCount, 1);
      expect(areaB.topCategory, 'إنارة الشوارع');
      expect(areaB.topCategoryCount, 1);
    });

    // T02
    test('Finds most frequent official category in the city', () {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'pothole'),
        makeReport('r3', 'pothole', areaId: 'area-b', areaName: 'Area B'),
        makeReport('r4', 'garbage'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'حفر الطرق');
      expect(section.overallTopCategoryCount, 3);
    });

    // T03
    test('Handles tied official categories', () {
      final reports = [
        makeReport('r1', 'garbage'),
        makeReport('r2', 'pothole'),
        makeReport('r3', 'garbage'),
        makeReport('r4', 'pothole'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'النفايات، حفر الطرق');

      expect(section.overallTopCategoryCount, 2);

      expect(section.statistics.single.topCategory, 'النفايات، حفر الطرق');

      expect(section.statistics.single.topCategoryCount, 2);
    });

    // T04
    test('Includes approved unassigned reports in city categories', () {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'garbage', areaId: null, areaName: null),
        makeReport('r3', 'garbage', areaId: ' ', areaName: null),
        makeReport('r4', 'pothole', areaId: null, reviewStatus: 'rejected'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.unassignedAreaCount, 3);
      expect(section.statistics.length, 1);
      expect(section.statistics.single.reportCount, 1);

      expect(section.statistics.single.topCategory, 'حفر الطرق');

      expect(section.overallTopCategory, 'النفايات');
      expect(section.overallTopCategoryCount, 2);
    });

    // T05
    test('Separates areas with identical names but different IDs', () {
      final reports = [
        makeReport(
          'r1',
          'pothole',
          areaId: 'area-a',
          areaName: 'Same Area Name',
        ),
        makeReport(
          'r2',
          'garbage',
          areaId: 'area-b',
          areaName: 'Same Area Name',
        ),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.statistics.length, 2);

      expect(
        section.statistics.map((area) => area.areaId),
        unorderedEquals(['area-a', 'area-b']),
      );

      expect(section.statistics[0].topCategory, 'حفر الطرق');

      expect(section.statistics[1].topCategory, 'النفايات');
    });

    // T06
    test('Handles empty reports', () {
      final section = AreaStatisticsSection.fromHomeData(makeHomeData([]));

      expect(section.statistics, isEmpty);
      expect(section.overallTopCategory, 'لا يوجد');
      expect(section.overallTopCategoryCount, 0);
      expect(section.unassignedAreaCount, 0);
    });

    // T07
    test('Excludes invalid official categories', () {
      final reports = [
        makeReport('r1', null),
        makeReport('r2', ''),
        makeReport('r3', '   '),
        makeReport('r4', 'roads'),
        makeReport('r5', 'unknown_category'),
        makeReport('r6', 'POTHOLE'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'لا يوجد');
      expect(section.overallTopCategoryCount, 0);

      expect(section.statistics.single.topCategoryCount, 0);

      expect(section.statistics.single.reportCount, 6);
    });

    // T08
    test('Excludes awaiting review reports from category statistics', () {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'garbage', reviewStatus: 'awaiting_review'),
        makeReport('r3', 'garbage', reviewStatus: 'awaiting_review'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'حفر الطرق');
      expect(section.overallTopCategoryCount, 1);
      expect(section.statistics.single.reportCount, 3);

      expect(section.statistics.single.awaitingReviewCount, 2);
    });

    // T09
    test('Excludes rejected reports from category statistics', () {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'garbage', reviewStatus: 'rejected'),
        makeReport('r3', 'garbage', reviewStatus: 'rejected'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'حفر الطرق');
      expect(section.overallTopCategoryCount, 1);
      expect(section.statistics.single.reportCount, 3);
      expect(section.statistics.single.rejectedCount, 2);
    });

    // T10
    test('Excludes legacy reports from category statistics', () {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'garbage', reviewStatus: null),
        makeReport('r3', 'garbage', reviewStatus: 'pending'),
        makeReport('r4', 'garbage', reviewStatus: ''),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'حفر الطرق');
      expect(section.overallTopCategoryCount, 1);
      expect(section.statistics.single.reportCount, 4);

      expect(section.statistics.single.awaitingReviewCount, 3);
    });

    // T11
    test('Never falls back to AI, citizen or legacy categories', () {
      final reports = [
        makeReport(
          'r1',
          null,
          category: 'pothole',
          aiPredictedCategory: 'garbage',
          citizenSelectedCategory: 'water_leak',
        ),
        makeReport(
          'r2',
          'invalid_category',
          category: 'pothole',
          aiPredictedCategory: 'garbage',
          citizenSelectedCategory: 'water_leak',
        ),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      expect(section.overallTopCategory, 'لا يوجد');
      expect(section.overallTopCategoryCount, 0);

      expect(section.statistics.single.topCategoryCount, 0);

      expect(section.statistics.single.reportCount, 2);
      expect(section.statistics.single.pendingCount, 2);
    });

    // T12
    test('Includes all reports in area totals and separates statuses', () {
      final reports = [
        makeReport('r1', 'pothole', reviewStatus: 'awaiting_review'),
        makeReport('r2', 'pothole', status: 'pending'),
        makeReport('r3', 'pothole', status: 'in_progress'),
        makeReport('r4', 'pothole', status: 'resolved'),
        makeReport('r5', 'garbage', reviewStatus: 'rejected'),
        makeReport('r6', null, status: 'pending'),
      ];

      final data = makeHomeData(reports);

      final section = AreaStatisticsSection.fromHomeData(data);

      final area = section.statistics.single;

      expect(data.totalCount, 6);
      expect(area.reportCount, 6);
      expect(area.awaitingReviewCount, 1);
      expect(area.pendingCount, 2);
      expect(area.inProgressCount, 1);
      expect(area.resolvedCount, 1);
      expect(area.rejectedCount, 1);

      expect(area.topCategory, 'حفر الطرق');
      expect(area.topCategoryCount, 3);
      expect(section.overallTopCategoryCount, 3);
    });

    // T13
    testWidgets('Displays area with highest report count', (tester) async {
      final reports = [
        makeReport('r1', 'pothole'),
        makeReport('r2', 'pothole'),
        makeReport('r3', 'garbage'),
        makeReport('r4', 'street_light', areaId: 'area-b', areaName: 'Area B'),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,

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

    // T14
    testWidgets(
      'Displays four area status counters and hides rejected counter',
      (tester) async {
        final reports = [
          makeReport('r1', 'pothole', reviewStatus: 'awaiting_review'),
          makeReport('r2', 'pothole', status: 'pending'),
          makeReport('r3', 'pothole', status: 'in_progress'),
          makeReport('r4', 'pothole', status: 'resolved'),
          makeReport('r5', 'garbage', reviewStatus: 'rejected'),
        ];

        final section = AreaStatisticsSection.fromHomeData(
          makeHomeData(reports),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,

            home: Scaffold(body: SingleChildScrollView(child: section)),
          ),
        );

        expect(find.text('بانتظار المراجعة: 1'), findsOneWidget);

        expect(find.text('قيد الانتظار: 1'), findsOneWidget);

        expect(find.text('قيد الإصلاح: 1'), findsOneWidget);

        expect(find.text('تم الحل: 1'), findsOneWidget);

        expect(find.text('مرفوضة: 1'), findsNothing);

        expect(tester.takeException(), isNull);
      },
    );

    // T15
    testWidgets('Displays message when no official categories exist', (
      tester,
    ) async {
      final reports = [
        makeReport('r1', 'pothole', reviewStatus: 'awaiting_review'),
        makeReport('r2', null),
      ];

      final section = AreaStatisticsSection.fromHomeData(makeHomeData(reports));

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,

          home: Scaffold(body: SingleChildScrollView(child: section)),
        ),
      );

      expect(
        find.text('التصنيف الرسمي الأكثر تكراراً في المدينة'),
        findsOneWidget,
      );

      expect(find.text('لا توجد تصنيفات رسمية معتمدة حالياً'), findsOneWidget);

      expect(find.text('لا توجد تصنيفات رسمية معتمدة'), findsOneWidget);

      expect(section.overallTopCategoryCount, 0);
      expect(tester.takeException(), isNull);
    });
  });
}
