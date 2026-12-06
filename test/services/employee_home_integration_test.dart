import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/models/employee_city_assignment.dart';
import 'package:city_issue_reporter/core/services/report_service.dart';
import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';

class FakeReportService implements ReportService {
  String? requestedEmployeeUid;
  String? requestedCityId;

  int assignmentRequests = 0;
  int reportRequests = 0;

  final List<ReportModel> reports;
  final bool failAssignment;
  final bool failReports;

  FakeReportService({
    List<ReportModel>? reports,
    this.failAssignment = false,
    this.failReports = false,
  }) : reports = reports ?? makeSampleReports();

  @override
  Future<EmployeeCityAssignment> getEmployeeCityAssignment(
    String employeeUid,
  ) async {
    assignmentRequests++;
    requestedEmployeeUid = employeeUid;

    if (failAssignment) {
      throw StateError('Employee city assignment unavailable.');
    }

    return EmployeeCityAssignment.fromMap({
      'role': 'employee',
      'accountStatus': 'active',
      'cityId': 'amman',
      'cityName': 'عمّان',
    });
  }

  @override
  Future<List<ReportModel>> getEmployeeReports(String cityId) async {
    reportRequests++;
    requestedCityId = cityId;

    if (failReports) {
      throw StateError('Unable to load city reports.');
    }

    return reports;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ReportModel makeReport(
  String id,
  String? areaId,
  String status,
  int day, {
  String? reviewStatus = 'approved',
  String? officialCategory = 'pothole',
}) {
  return ReportModel(
    reportId: id,
    citizenId: 'test-citizen',
    cityId: 'amman',
    cityName: 'عمّان',
    areaId: areaId,
    areaName: areaId,
    category: 'garbage',
    aiPredictedCategory: 'street_light',
    citizenSelectedCategory: 'water_leak',
    officialCategory: officialCategory,
    reviewStatus: reviewStatus,
    description: 'Test report $id',
    status: status,
    priority: 'medium',
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime.utc(2026, 1, day),
  );
}

List<ReportModel> makeSampleReports() {
  return [
    makeReport('r1', 'area-a', 'pending', 1),
    makeReport('r2', 'area-a', 'in_progress', 2),
    makeReport('r3', 'area-b', 'resolved', 3, officialCategory: 'garbage'),
    makeReport('r4', null, 'pending', 4),
    makeReport(
      'r5',
      'area-a',
      'pending',
      5,
      reviewStatus: 'awaiting_review',
      officialCategory: 'garbage',
    ),
    makeReport(
      'r6',
      'area-b',
      'pending',
      6,
      reviewStatus: 'rejected',
      officialCategory: 'garbage',
    ),
    makeReport(
      'r7',
      null,
      'pending',
      7,
      reviewStatus: null,
      officialCategory: null,
    ),
    makeReport(
      'r8',
      'area-b',
      'pending',
      8,
      officialCategory: 'invalid_category',
    ),
  ];
}

void main() {
  group('Employee Home City-Based Integration', () {
    late FakeReportService fake;
    late EmployeeHomeService service;

    setUp(() {
      fake = FakeReportService();

      service = EmployeeHomeService(reportService: fake);
    });

    // T01
    test('loads the correct employee city assignment', () async {
      final data = await service.load('test-employee');

      expect(fake.requestedEmployeeUid, 'test-employee');

      expect(data.cityId, 'amman');
      expect(data.cityName, 'عمّان');
    });

    // T02
    test('requests employee city assignment only once', () async {
      await service.load('test-employee');

      expect(fake.assignmentRequests, 1);
      expect(fake.reportRequests, 1);
    });

    // T03
    test('requests reports for the assigned city', () async {
      final data = await service.load('test-employee');

      expect(fake.requestedCityId, 'amman');

      expect(data.reports.every((report) => report.cityId == 'amman'), isTrue);

      expect(data.reports.length, 8);
    });

    // T04
    test('calculates total reports and five status counters', () async {
      final data = await service.load('test-employee');

      expect(data.totalCount, 8);

      expect(data.awaitingReviewCount, 2);
      expect(data.pendingCount, 3);
      expect(data.inProgressCount, 1);
      expect(data.resolvedCount, 1);
      expect(data.rejectedCount, 1);

      final countedReports =
          data.awaitingReviewCount +
          data.pendingCount +
          data.inProgressCount +
          data.resolvedCount +
          data.rejectedCount;

      expect(countedReports, data.totalCount);
    });

    // T05
    test('calculates area statistics for all review statuses', () async {
      final data = await service.load('test-employee');

      expect(data.areaStatistics.length, 2);

      final areaA = data.areaStatistics.firstWhere(
        (area) => area.areaId == 'area-a',
      );

      final areaB = data.areaStatistics.firstWhere(
        (area) => area.areaId == 'area-b',
      );

      expect(areaA.totalCount, 3);
      expect(areaA.awaitingReviewCount, 1);
      expect(areaA.pendingCount, 1);
      expect(areaA.inProgressCount, 1);
      expect(areaA.resolvedCount, 0);
      expect(areaA.rejectedCount, 0);

      expect(areaB.totalCount, 3);
      expect(areaB.awaitingReviewCount, 0);
      expect(areaB.pendingCount, 1);
      expect(areaB.inProgressCount, 0);
      expect(areaB.resolvedCount, 1);
      expect(areaB.rejectedCount, 1);

      expect(data.areaStatistics.map((area) => area.areaId).toList(), [
        'area-a',
        'area-b',
      ]);
    });

    // T06
    test('includes unassigned reports in city totals only', () async {
      final data = await service.load('test-employee');

      expect(data.unassignedAreaCount, 2);
      expect(data.totalCount, 8);

      final assignedCount = data.areaStatistics.fold<int>(
        0,
        (sum, area) => sum + area.totalCount,
      );

      expect(assignedCount, 6);

      expect(assignedCount + data.unassignedAreaCount, data.totalCount);
    });

    // T07
    test('returns the latest three reports in descending order', () async {
      final data = await service.load('test-employee');

      expect(data.latestReports.length, 3);

      expect(data.latestReports.map((report) => report.reportId).toList(), [
        'r8',
        'r7',
        'r6',
      ]);

      expect(data.reports.map((report) => report.reportId).toList(), [
        'r8',
        'r7',
        'r6',
        'r5',
        'r4',
        'r3',
        'r2',
        'r1',
      ]);
    });

    // T08
    test(
      'connects home data to approved official category statistics',
      () async {
        final data = await service.load('test-employee');

        final section = AreaStatisticsSection.fromHomeData(data);

        expect(section.overallTopCategory, 'حفر الطرق');

        expect(section.overallTopCategoryCount, 3);
        expect(section.unassignedAreaCount, 2);

        final areaA = section.statistics.firstWhere(
          (area) => area.areaId == 'area-a',
        );

        final areaB = section.statistics.firstWhere(
          (area) => area.areaId == 'area-b',
        );

        expect(areaA.topCategory, 'حفر الطرق');
        expect(areaA.topCategoryCount, 2);
        expect(areaA.reportCount, 3);

        expect(areaB.topCategory, 'النفايات');
        expect(areaB.topCategoryCount, 1);
        expect(areaB.reportCount, 3);
      },
    );

    // T09
    test('handles a city without reports', () async {
      final emptyFake = FakeReportService(reports: []);

      final emptyService = EmployeeHomeService(reportService: emptyFake);

      final data = await emptyService.load('test-employee');

      expect(data.cityId, 'amman');
      expect(data.cityName, 'عمّان');

      expect(data.totalCount, 0);
      expect(data.awaitingReviewCount, 0);
      expect(data.pendingCount, 0);
      expect(data.inProgressCount, 0);
      expect(data.resolvedCount, 0);
      expect(data.rejectedCount, 0);

      expect(data.reports, isEmpty);
      expect(data.latestReports, isEmpty);
      expect(data.areaStatistics, isEmpty);
      expect(data.unassignedAreaCount, 0);

      final section = AreaStatisticsSection.fromHomeData(data);

      expect(section.overallTopCategoryCount, 0);
    });

    // T10
    test('stops loading when employee assignment fails', () async {
      final failingFake = FakeReportService(failAssignment: true);

      final failingService = EmployeeHomeService(reportService: failingFake);

      await expectLater(
        failingService.load('test-employee'),
        throwsA(isA<StateError>()),
      );

      expect(failingFake.assignmentRequests, 1);
      expect(failingFake.reportRequests, 0);
    });

    // T11
    test('propagates city report loading errors', () async {
      final failingFake = FakeReportService(failReports: true);

      final failingService = EmployeeHomeService(reportService: failingFake);

      await expectLater(
        failingService.load('test-employee'),
        throwsA(isA<StateError>()),
      );

      expect(failingFake.assignmentRequests, 1);
      expect(failingFake.reportRequests, 1);
      expect(failingFake.requestedCityId, 'amman');
    });

    // T12
    test('does not mutate the original reports list', () async {
      final originalOrder = fake.reports
          .map((report) => report.reportId)
          .toList();

      final data = await service.load('test-employee');

      expect(
        fake.reports.map((report) => report.reportId).toList(),
        originalOrder,
      );

      expect(data.reports.first.reportId, 'r8');
      expect(fake.reports.first.reportId, 'r1');

      expect(identical(data.reports, fake.reports), isFalse);
    });
  });
}
