import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/models/report_categories.dart';
import 'package:flutter_test/flutter_test.dart';

import 'services/employee_home_integration_test.dart' as fixture;

void main() {
  test(
    'EM08 keeps city totals and reassigns only the corrected report',
    () async {
      final reports = [
        fixture.makeReport('1', 'a', 'pending', 1),
        fixture.makeReport('2', 'a', 'In Progress', 2),
        fixture.makeReport('3', 'a', 'pending', 3, reviewStatus: 'rejected'),
        fixture.makeReport(
          '4',
          'b',
          'in-progress',
          4,
          officialCategory: 'garbage',
        ),
        fixture.makeReport(
          '5',
          'b',
          'pending',
          5,
          reviewStatus: 'awaiting_review',
        ),
        fixture.makeReport(
          '6',
          null,
          'in_progress',
          6,
          officialCategory: 'garbage',
        ),
      ];
      Future<void> check(int a, int b) async {
        final data = await EmployeeHomeService(
          reportService: fixture.FakeReportService(reports: reports),
        ).load('employee');
        expect(data.totalCount, 6);
        expect(data.rejectedCount, 1);
        expect(data.awaitingReviewCount, 1);
        expect(data.pendingCount, 1);
        expect(data.inProgressCount, 3);
        expect(data.unassignedAreaCount, 1);
        expect(
          {
            for (final area in data.areaStatistics)
              area.areaId: area.approvedCount,
          },
          {'a': a, 'b': b},
        );
        final view = AreaStatisticsSection.fromHomeData(data);
        expect(view.overallTopCategoryCount, 2);
        expect(view.overallTopCategory, 'النفايات، حفر الطرق');
      }

      await check(2, 1);
      reports[0] = ReportModel.fromMap({
        ...reports[0].toSnapshotMap(),
        'officialLatitude': 32.5,
        'officialLongitude': 35.9,
        'officialAreaId': 'b',
        'officialAreaName': 'ب',
      }, '1');
      await check(1, 2);
    },
  );
  test('employee decisions update counters and official category on reload', () async {
    final reports = [
      fixture.makeReport(
        'reviewed',
        'a',
        'pending',
        1,
        reviewStatus: 'awaiting_review',
        officialCategory: null,
      ),
      fixture.makeReport(
        'rejected',
        'a',
        'pending',
        2,
        reviewStatus: 'awaiting_review',
        officialCategory: null,
      ),
    ];
    final service = EmployeeHomeService(
      reportService: fixture.FakeReportService(reports: reports),
    );

    void update(int index, Map<String, dynamic> changes) {
      final old = reports[index];
      reports[index] = ReportModel.fromMap({
        ...old.toSnapshotMap(),
        ...changes,
      }, old.reportId);
    }

    Future<void> check({
      required int awaiting,
      required int pending,
      required int inProgress,
      required int resolved,
      required int rejected,
      required String? official,
    }) async {
      final data = await service.load('employee');
      final view = AreaStatisticsSection.fromHomeData(data);
      expect(data.totalCount, 2);
      expect(data.awaitingReviewCount, awaiting);
      expect(data.pendingCount, pending);
      expect(data.inProgressCount, inProgress);
      expect(data.resolvedCount, resolved);
      expect(data.rejectedCount, rejected);
      final area = data.areaStatistics.single;
      expect(area.totalCount, 2);
      expect(area.approvedCount, pending + inProgress + resolved);
      expect(area.awaitingReviewCount, awaiting);
      expect(area.pendingCount, pending);
      expect(area.inProgressCount, inProgress);
      expect(area.resolvedCount, resolved);
      expect(area.rejectedCount, rejected);
      expect(view.overallTopCategoryCount, official == null ? 0 : 1);
      expect(view.statistics.single.topCategoryCount, official == null ? 0 : 1);
      if (official != null) {
        expect(view.overallTopCategory, ReportCategories.label(official));
        expect(
          view.statistics.single.topCategory,
          ReportCategories.label(official),
        );
      }
      final reviewed = data.reports.firstWhere(
        (report) => report.reportId == 'reviewed',
      );
      expect(reviewed.approvedStatisticsCategory, official);
      expect(reviewed.priority, official == 'damaged_sidewalk' ? 'high' : 'medium');
      expect(reviewed.citizenSelectedCategory, 'water_leak');
      expect(reviewed.aiPredictedCategory, 'street_light');
    }

    await check(
      awaiting: 2,
      pending: 0,
      inProgress: 0,
      resolved: 0,
      rejected: 0,
      official: null,
    );
    update(0, {'reviewStatus': 'approved', 'officialCategory': 'pothole'});
    update(1, {'reviewStatus': 'rejected', 'rejectionReason': 'Test reason'});
    await check(
      awaiting: 0,
      pending: 1,
      inProgress: 0,
      resolved: 0,
      rejected: 1,
      official: 'pothole',
    );
    update(0, {'officialCategory': 'damaged_sidewalk', 'priority': 'high'});
    await check(
      awaiting: 0,
      pending: 1,
      inProgress: 0,
      resolved: 0,
      rejected: 1,
      official: 'damaged_sidewalk',
    );
    update(0, {'status': 'in_progress'});
    await check(
      awaiting: 0,
      pending: 0,
      inProgress: 1,
      resolved: 0,
      rejected: 1,
      official: 'damaged_sidewalk',
    );
    update(0, {'status': 'resolved'});
    await check(
      awaiting: 0,
      pending: 0,
      inProgress: 0,
      resolved: 1,
      rejected: 1,
      official: 'damaged_sidewalk',
    );
  });
}
