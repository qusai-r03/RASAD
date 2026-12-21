import 'package:city_issue_reporter/core/services/report_service.dart';
import 'package:city_issue_reporter/features/complaints/logic/complaint_review_draft.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';
import 'package:city_issue_reporter/models/report_categories.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'services/employee_home_integration_test.dart' as fixture;

import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';

void main() {
  test('review, editing and submission share four keys and distinct icons', () {
    const keys = {'pothole', 'garbage', 'damaged_sidewalk', 'stray_dogs'};
    expect(ComplaintReviewDraft.categories, keys);
    expect(ReportService.allowedCategories, keys);
    expect(keys.map(ReportCategories.icon).toSet(), hasLength(4));
    for (final key in keys) {
      expect(ReportCategories.submissionKey(ReportCategories.label(key)), key);
    }
    for (final old in ['water_leak', 'street_light', 'unknown']) {
      expect(
        ComplaintReviewDraft(
          decision: 'approved',
          officialCategory: old,
          priority: 'high',
        ).validate(),
        isNotEmpty,
      );
    }
  });

  test(
    'corrected area supersedes original and may become unassigned',
    () async {
      final raw = fixture.makeReport('1', 'a', 'In Progress', 1).toSnapshotMap()
        ..addAll({
          'officialLatitude': 32.5,
          'officialLongitude': 35.9,
          'officialAreaId': 'b',
          'officialAreaName': 'ب',
          'officialCategory': 'stray_dogs',
        });
      final moved = ReportModel.fromMap(raw, '1');
      final missing = ReportModel.fromMap({
        ...raw,
        'reportId': '2',
        'officialAreaId': null,
        'officialAreaName': null,
      }, '2');
      final data = await EmployeeHomeService(
        reportService: fixture.FakeReportService(reports: [moved, missing]),
      ).load('employee');
      expect(data.totalCount, 2);
      expect(data.inProgressCount, 2);
      expect(moved.normalizedStatus, 'in_progress');
      expect(data.unassignedAreaCount, 1);
      expect(data.areaStatistics.single.areaId, 'b');
      expect(data.areaStatistics.single.areaName, 'ب');
      expect(moved.areaId, 'a');
      final section = AreaStatisticsSection.fromHomeData(data);
      expect(section.statistics.single.topCategory, 'الكلاب الضالة');
      expect(section.statistics.single.topCategoryCount, 1);
      expect(section.overallTopCategoryCount, 2);
    },
  );

  testWidgets('approved area ties exclude rejected and awaiting votes', (
    tester,
  ) async {
    final data = await EmployeeHomeService(
      reportService: fixture.FakeReportService(
        reports: [
          fixture.makeReport('1', 'a', 'pending', 1, reviewStatus: 'rejected'),
          fixture.makeReport(
            '2',
            'a',
            'pending',
            2,
            reviewStatus: 'awaiting_review',
          ),
          fixture.makeReport(
            '3',
            'b',
            'resolved',
            3,
            officialCategory: 'stray_dogs',
          ),
          fixture.makeReport(
            '4',
            'c',
            'pending',
            4,
            officialCategory: 'damaged_sidewalk',
          ),
        ],
      ),
    ).load('employee');
    final section = AreaStatisticsSection.fromHomeData(data);
    expect(section.overallTopCategory, 'الأرصفة المتضررة، الكلاب الضالة');
    expect(data.areaStatistics.first.approvedCount, 0);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: section)),
      ),
    );
    expect(find.text('b، c'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
