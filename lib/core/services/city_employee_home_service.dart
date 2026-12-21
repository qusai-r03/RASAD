import '../../models/report_model.dart';
import 'report_service.dart';

class AreaReportStats {
  final String areaId;
  final String areaName;

  final int totalCount;
  final int approvedCount;
  final int awaitingReviewCount;
  final int pendingCount;
  final int inProgressCount;
  final int resolvedCount;
  final int rejectedCount;

  const AreaReportStats({
    required this.areaId,
    required this.areaName,
    required this.totalCount,
    required this.approvedCount,
    required this.awaitingReviewCount,
    required this.pendingCount,
    required this.inProgressCount,
    required this.resolvedCount,
    required this.rejectedCount,
  });
}

class EmployeeHomeData {
  final String cityId;
  final String cityName;

  final List<ReportModel> reports;

  final int awaitingReviewCount;
  final int pendingCount;
  final int inProgressCount;
  final int resolvedCount;
  final int rejectedCount;

  final List<AreaReportStats> areaStatistics;
  final int unassignedAreaCount;

  const EmployeeHomeData({
    required this.cityId,
    required this.cityName,
    required this.reports,
    required this.awaitingReviewCount,
    required this.pendingCount,
    required this.inProgressCount,
    required this.resolvedCount,
    required this.rejectedCount,
    this.areaStatistics = const [],
    this.unassignedAreaCount = 0,
  });

  List<ReportModel> get latestReports => reports.take(3).toList();

  int get totalCount => reports.length;
}

class EmployeeHomeService {
  final ReportService _reportService;

  EmployeeHomeService({ReportService? reportService})
    : _reportService = reportService ?? ReportService();

  // Normalize supported status formats.
  static String _normalizeStatus(String? status) {
    return (status ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[\s_-]+'),
      '',
    );
  }

  // Legacy reports without a review status
  // are treated as awaiting review.
  static bool _isAwaitingReview(ReportModel report) {
    final reviewStatus = _normalizeStatus(report.reviewStatus);

    return reviewStatus.isEmpty ||
        reviewStatus == 'pending' ||
        reviewStatus == 'awaitingreview';
  }

  static bool _isApproved(ReportModel report) {
    return report.reviewStatus == 'approved';
  }

  static bool _isRejected(ReportModel report) {
    return _normalizeStatus(report.reviewStatus) == 'rejected';
  }

  static int _countAwaitingReview(Iterable<ReportModel> reports) {
    return reports.where(_isAwaitingReview).length;
  }

  static int _countRejected(Iterable<ReportModel> reports) {
    return reports.where(_isRejected).length;
  }

  // Operational statuses count approved reports only.
  static int _countApprovedStatus(
    Iterable<ReportModel> reports,
    String status,
  ) {
    final target = _normalizeStatus(status);

    return reports.where((report) {
      return _isApproved(report) && _normalizeStatus(report.status) == target;
    }).length;
  }

  // Areas are used for statistics, not authorization.
  static List<AreaReportStats> aggregateByArea(List<ReportModel> reports) {
    final groupedReports = <String, List<ReportModel>>{};

    for (final report in reports) {
      final areaId = report.effectiveAreaId;

      if (areaId == null || areaId.isEmpty) {
        continue;
      }

      groupedReports.putIfAbsent(areaId, () => []).add(report);
    }

    final statistics = <AreaReportStats>[];

    for (final entry in groupedReports.entries) {
      final areaReports = entry.value;

      final name = areaReports
          .map((report) => report.effectiveAreaName)
          .whereType<String>()
          .where((name) => name.isNotEmpty)
          .firstOrNull;

      statistics.add(
        AreaReportStats(
          areaId: entry.key,
          areaName: name ?? entry.key,

          // Include all reports assigned to this area.
          totalCount: areaReports.length,
          approvedCount: areaReports.where(_isApproved).length,

          awaitingReviewCount: _countAwaitingReview(areaReports),

          pendingCount: _countApprovedStatus(areaReports, 'pending'),

          inProgressCount: _countApprovedStatus(areaReports, 'in_progress'),

          resolvedCount: _countApprovedStatus(areaReports, 'resolved'),

          rejectedCount: _countRejected(areaReports),
        ),
      );
    }

    // Sort by report count, then area ID for stable ordering.
    statistics.sort((a, b) {
      final comparison = b.totalCount.compareTo(a.totalCount);

      if (comparison != 0) {
        return comparison;
      }

      return a.areaId.compareTo(b.areaId);
    });

    return statistics;
  }

  Future<EmployeeHomeData> load(String employeeUid) async {
    // Fetch city ID and city name in one profile read.
    final assignment = await _reportService.getEmployeeCityAssignment(
      employeeUid,
    );

    final cityId = assignment.cityId;
    final cityName = assignment.cityName;

    // Fetch reports belonging to the employee's city.
    final reports = List<ReportModel>.of(
      await _reportService.getEmployeeReports(cityId),
    );

    // Newest reports first.
    reports.sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : a.reportId.compareTo(b.reportId);
    });

    // Aggregate all city reports by area.
    final areaStatistics = aggregateByArea(reports);

    // Reports without an assigned area remain in city totals.
    final unassignedAreaCount = reports.where((report) {
      final areaId = report.effectiveAreaId;

      return areaId == null || areaId.isEmpty;
    }).length;

    return EmployeeHomeData(
      cityId: cityId,
      cityName: cityName,
      reports: reports,

      awaitingReviewCount: _countAwaitingReview(reports),

      pendingCount: _countApprovedStatus(reports, 'pending'),

      inProgressCount: _countApprovedStatus(reports, 'in_progress'),

      resolvedCount: _countApprovedStatus(reports, 'resolved'),

      rejectedCount: _countRejected(reports),

      areaStatistics: areaStatistics,
      unassignedAreaCount: unassignedAreaCount,
    );
  }
}
