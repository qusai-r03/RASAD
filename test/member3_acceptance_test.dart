import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';
import 'package:city_issue_reporter/models/report_model.dart';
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
}
