
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/core/services/report_service.dart';
import 'package:city_issue_reporter/core/services/employee_home_service.dart';

class FakeReportService implements ReportService {
  String? requestedEmployeeUid;
  String? requestedMunicipalityId;

  @override
  Future<String> getEmployeeMunicipalityId(String employeeUid) async {
    requestedEmployeeUid = employeeUid;
    return 'test-municipality';
  }

  @override
  Future<List<ReportModel>> getEmployeeReports(
    String municipalityId,
  ) async {
    requestedMunicipalityId = municipalityId;

    return [
      makeReport('r1', 'area-a', 'pending', 1),
      makeReport('r2', 'area-a', 'in_progress', 2),
      makeReport('r3', 'area-b', 'resolved', 3),
      makeReport('r4', null, 'pending', 4),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

ReportModel makeReport(
  String id,
  String? areaId,
  String status,
  int day,
) {
  return ReportModel(
    reportId: id,
    citizenId: 'test-citizen',
    municipalityId: 'test-municipality',
    areaId: areaId,
    areaName: areaId,
    category: 'roads',
    description: 'Test report',
    status: status,
    priority: 'medium',
    latitude: 0,
    longitude: 0,
    createdAt: DateTime.utc(2026, 1, day),
  );
}

void main() {
  test('Employee dashboard loads correct municipality statistics', () async {
    final fake = FakeReportService();

    final service = EmployeeHomeService(
      reportService: fake,
    );

    final data = await service.load('test-employee');

    expect(fake.requestedEmployeeUid, 'test-employee');
    expect(fake.requestedMunicipalityId, 'test-municipality');

    expect(data.municipalityId, 'test-municipality');
    expect(data.totalCount, 4);

    expect(data.pendingCount, 2);
    expect(data.inProgressCount, 1);
    expect(data.resolvedCount, 1);

    expect(data.areaStatistics.length, 2);
    expect(data.unassignedAreaCount, 1);

    expect(
      data.areaStatistics
          .firstWhere((area) => area.areaId == 'area-a')
          .totalCount,
      2,
    );

    expect(data.latestReports.length, 3);
    expect(data.latestReports.first.reportId, 'r4');
  });
}
