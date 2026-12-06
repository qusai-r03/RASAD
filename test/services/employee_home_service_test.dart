import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';

ReportModel makeReport({
  required String id,
  String? areaId = 'area-a',
  String? areaName = 'Area A',
  String status = 'pending',
  String? reviewStatus = 'approved',
  String? officialCategory = 'pothole',
}) {
  return ReportModel(
    reportId: id,
    citizenId: 'test-citizen',
    cityId: 'amman',
    cityName: 'Amman',
    areaId: areaId,
    areaName: areaName,
    category: 'pothole',
    officialCategory: officialCategory,
    reviewStatus: reviewStatus,
    description: 'Test report',
    status: status,
    priority: 'medium',
    latitude: 0,
    longitude: 0,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('EmployeeHomeService city-based area aggregation', () {
    // T01
    test('groups approved reports and counts operational statuses', () {
      final reports = [
        makeReport(id: 'r1', status: 'pending'),
        makeReport(id: 'r2', status: 'in_progress'),
        makeReport(id: 'r3', status: 'resolved'),
        makeReport(id: 'r4', areaId: 'area-b', areaName: 'Area B'),
      ];

      final results = EmployeeHomeService.aggregateByArea(reports);

      expect(results.length, 2);

      final areaA = results.firstWhere((area) => area.areaId == 'area-a');

      expect(areaA.totalCount, 3);
      expect(areaA.awaitingReviewCount, 0);
      expect(areaA.pendingCount, 1);
      expect(areaA.inProgressCount, 1);
      expect(areaA.resolvedCount, 1);
      expect(areaA.rejectedCount, 0);

      final areaB = results.firstWhere((area) => area.areaId == 'area-b');

      expect(areaB.totalCount, 1);
      expect(areaB.pendingCount, 1);
    });

    // T02
    test('awaiting review reports are not operational reports', () {
      final reports = [
        makeReport(
          id: 'r1',
          reviewStatus: 'awaiting_review',
          status: 'pending',
        ),
        makeReport(
          id: 'r2',
          reviewStatus: 'awaiting_review',
          status: 'resolved',
        ),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.totalCount, 2);
      expect(area.awaitingReviewCount, 2);
      expect(area.pendingCount, 0);
      expect(area.inProgressCount, 0);
      expect(area.resolvedCount, 0);
      expect(area.rejectedCount, 0);
    });

    // T03
    test('rejected reports are counted separately', () {
      final reports = [
        makeReport(id: 'r1', reviewStatus: 'rejected', status: 'pending'),
        makeReport(id: 'r2', reviewStatus: 'rejected', status: 'resolved'),
        makeReport(id: 'r3', reviewStatus: 'approved', status: 'pending'),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.totalCount, 3);
      expect(area.rejectedCount, 2);
      expect(area.pendingCount, 1);
      expect(area.resolvedCount, 0);
      expect(area.inProgressCount, 0);
      expect(area.awaitingReviewCount, 0);
    });

    // T04
    test('legacy review statuses are treated as awaiting review', () {
      final reports = [
        makeReport(id: 'r1', reviewStatus: null),
        makeReport(id: 'r2', reviewStatus: 'pending', status: 'resolved'),
        makeReport(id: 'r3', reviewStatus: ''),
        makeReport(id: 'r4', reviewStatus: ' '),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.totalCount, 4);
      expect(area.awaitingReviewCount, 4);
      expect(area.pendingCount, 0);
      expect(area.inProgressCount, 0);
      expect(area.resolvedCount, 0);
      expect(area.rejectedCount, 0);
    });

    // T05
    test('invalid official categories do not affect operational counts', () {
      final reports = [
        makeReport(id: 'r1', officialCategory: null, status: 'pending'),
        makeReport(
          id: 'r2',
          officialCategory: 'invalid_category',
          status: 'resolved',
        ),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.totalCount, 2);
      expect(area.pendingCount, 1);
      expect(area.resolvedCount, 1);

      for (final report in reports) {
        expect(report.approvedStatisticsCategory, isNull);
      }
    });

    // T06
    test('excludes reports without valid area identifiers', () {
      final reports = [
        makeReport(id: 'r1', areaId: null),
        makeReport(id: 'r2', areaId: ''),
        makeReport(id: 'r3', areaId: ' '),
        makeReport(id: 'r4', areaId: 'area-a'),
      ];

      final results = EmployeeHomeService.aggregateByArea(reports);

      expect(results.length, 1);
      expect(results.single.areaId, 'area-a');
      expect(results.single.totalCount, 1);
    });

    // T07
    test('returns empty statistics for no reports', () {
      final results = EmployeeHomeService.aggregateByArea([]);

      expect(results, isEmpty);
    });

    // T08
    test('sorts areas by report count in descending order', () {
      final reports = [
        makeReport(id: 'r1', areaId: 'area-a'),
        makeReport(id: 'r2', areaId: 'area-b'),
        makeReport(id: 'r3', areaId: 'area-b'),
        makeReport(id: 'r4', areaId: 'area-b'),
        makeReport(id: 'r5', areaId: 'area-c'),
        makeReport(id: 'r6', areaId: 'area-c'),
      ];

      final results = EmployeeHomeService.aggregateByArea(reports);

      expect(results.map((area) => area.areaId).toList(), [
        'area-b',
        'area-c',
        'area-a',
      ]);

      expect(results.map((area) => area.totalCount).toList(), [3, 2, 1]);
    });

    // T09
    test('uses area ID as a stable tie breaker', () {
      final reports = [
        makeReport(id: 'r1', areaId: 'area-c'),
        makeReport(id: 'r2', areaId: 'area-b'),
        makeReport(id: 'r3', areaId: 'area-a'),
      ];

      final results = EmployeeHomeService.aggregateByArea(reports);

      expect(results.map((area) => area.areaId).toList(), [
        'area-a',
        'area-b',
        'area-c',
      ]);
    });

    // T10
    test('falls back to area ID when area name is missing', () {
      final reports = [
        makeReport(id: 'r1', areaId: 'area-a', areaName: null),
        makeReport(id: 'r2', areaId: 'area-a', areaName: ' '),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.areaName, 'area-a');
      expect(area.totalCount, 2);
    });

    // T11
    test('unknown statuses remain in totals without false classification', () {
      final reports = [
        makeReport(id: 'r1', reviewStatus: 'unknown_review'),
        makeReport(
          id: 'r2',
          reviewStatus: 'approved',
          status: 'unknown_status',
        ),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.totalCount, 2);
      expect(area.awaitingReviewCount, 0);
      expect(area.pendingCount, 0);
      expect(area.inProgressCount, 0);
      expect(area.resolvedCount, 0);
      expect(area.rejectedCount, 0);
    });

    // T12
    test('normalizes supported operational status formats', () {
      final reports = [
        makeReport(id: 'r1', status: 'in_progress'),
        makeReport(id: 'r2', status: 'In Progress'),
        makeReport(id: 'r3', status: 'in-progress'),
        makeReport(id: 'r4', status: ' IN_PROGRESS '),
      ];

      final area = EmployeeHomeService.aggregateByArea(reports).single;

      expect(area.totalCount, 4);
      expect(area.inProgressCount, 4);
      expect(area.pendingCount, 0);
      expect(area.resolvedCount, 0);
    });

    // T13
    test('keeps areas with the same name but different IDs separate', () {
      final reports = [
        makeReport(id: 'r1', areaId: 'area-a', areaName: 'Shared Name'),
        makeReport(id: 'r2', areaId: 'area-b', areaName: 'Shared Name'),
      ];

      final results = EmployeeHomeService.aggregateByArea(reports);

      expect(results.length, 2);
      expect(results[0].areaId, 'area-a');
      expect(results[1].areaId, 'area-b');
      expect(results[0].totalCount, 1);
      expect(results[1].totalCount, 1);
    });
  });
}
