import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/core/services/employee_home_service.dart';

ReportModel makeReport({
  required String id,
  String? areaId,
  String? areaName,
  required String status,
}) {
  return ReportModel(
    reportId: id,
    citizenId: 'test-citizen',
    municipalityId: 'test-municipality',
    areaId: areaId,
    areaName: areaName,
    category: 'roads',
    description: 'Test report',
    status: status,
    priority: 'medium',
    latitude: 0,
    longitude: 0,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('EmployeeHomeService area aggregation', () {
    test('groups reports by area and counts statuses', () {
      final reports = [
        makeReport(
          id: 'r1',
          areaId: 'area-a',
          areaName: 'Area A',
          status: 'pending',
        ),
        makeReport(
          id: 'r2',
          areaId: 'area-a',
          areaName: 'Area A',
          status: 'in_progress',
        ),
        makeReport(
          id: 'r3',
          areaId: 'area-a',
          areaName: 'Area A',
          status: 'resolved',
        ),
        makeReport(
          id: 'r4',
          areaId: 'area-b',
          areaName: 'Area B',
          status: 'pending',
        ),
      ];

      final results =
          EmployeeHomeService.aggregateByArea(reports);

      expect(results.length, 2);

      final areaA = results.firstWhere(
        (area) => area.areaId == 'area-a',
      );

      expect(areaA.totalCount, 3);
      expect(areaA.pendingCount, 1);
      expect(areaA.inProgressCount, 1);
      expect(areaA.resolvedCount, 1);

      final areaB = results.firstWhere(
        (area) => area.areaId == 'area-b',
      );

      expect(areaB.totalCount, 1);
      expect(areaB.pendingCount, 1);
    });

    test('excludes reports without area identifiers', () {
      final reports = [
        makeReport(
          id: 'r1',
          areaId: null,
          status: 'pending',
        ),
        makeReport(
          id: 'r2',
          areaId: ' ',
          status: 'resolved',
        ),
        makeReport(
          id: 'r3',
          areaId: 'area-a',
          status: 'pending',
        ),
      ];

      final results =
          EmployeeHomeService.aggregateByArea(reports);

      expect(results.length, 1);
      expect(results.first.areaId, 'area-a');
      expect(results.first.totalCount, 1);
    });

    test('returns empty statistics for no reports', () {
      final results =
          EmployeeHomeService.aggregateByArea([]);

      expect(results, isEmpty);
    });
  });
}
