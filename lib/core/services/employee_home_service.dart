import '../../models/report_model.dart';
import 'report_service.dart';

class AreaReportStats {
  final String areaId;
  final String areaName;
  final int totalCount;
  final int pendingCount;
  final int inProgressCount;
  final int resolvedCount;

  const AreaReportStats({
    required this.areaId,
    required this.areaName,
    required this.totalCount,
    required this.pendingCount,
    required this.inProgressCount,
    required this.resolvedCount,
  });
}

class EmployeeHomeData {
  final String municipalityId;
  final List<ReportModel> reports;
  final int pendingCount;
  final int inProgressCount;
  final int resolvedCount;

  final List<AreaReportStats> areaStatistics;
  final int unassignedAreaCount;

  const EmployeeHomeData({
    required this.municipalityId,
    required this.reports,
    required this.pendingCount,
    required this.inProgressCount,
    required this.resolvedCount,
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

  // Normalize all supported status formats.
  static String _normalizeStatus(String status) {
    return status.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
  }

  static int _countStatus(Iterable<ReportModel> reports, String status) {
    final target = _normalizeStatus(status);

    return reports
        .where((report) => _normalizeStatus(report.status) == target)
        .length;
  }

  // Aggregate reports by their assigned area.
  static List<AreaReportStats> aggregateByArea(List<ReportModel> reports) {
    final groupedReports = <String, List<ReportModel>>{};

    for (final report in reports) {
      final areaId = report.areaId?.trim();

      if (areaId == null || areaId.isEmpty) {
        continue;
      }

      groupedReports.putIfAbsent(areaId, () => []).add(report);
    }

    final statistics = <AreaReportStats>[];

    for (final entry in groupedReports.entries) {
      final areaReports = entry.value;

      final name = areaReports
          .map((report) => report.areaName?.trim())
          .whereType<String>()
          .where((name) => name.isNotEmpty)
          .firstOrNull;

      statistics.add(
        AreaReportStats(
          areaId: entry.key,
          areaName: name ?? entry.key,
          totalCount: areaReports.length,
          pendingCount: _countStatus(areaReports, 'pending'),
          inProgressCount: _countStatus(areaReports, 'in progress'),
          resolvedCount: _countStatus(areaReports, 'resolved'),
        ),
      );
    }

    statistics.sort((a, b) => b.totalCount.compareTo(a.totalCount));

    return statistics;
  }

  Future<EmployeeHomeData> load(String employeeUid) async {
    // Get the employee's municipality.
    final municipalityId = await _reportService.getEmployeeMunicipalityId(
      employeeUid,
    );

    // Fetch reports belonging to that municipality only.
    final reports = await _reportService.getEmployeeReports(municipalityId);

    // Newest reports first.
    reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // Calculate area statistics.
    final areaStatistics = aggregateByArea(reports);

    // Count reports without an assigned area.
    final unassignedAreaCount = reports.where((report) {
      final areaId = report.areaId?.trim();

      return areaId == null || areaId.isEmpty;
    }).length;

    return EmployeeHomeData(
      municipalityId: municipalityId,
      reports: reports,
      pendingCount: _countStatus(reports, 'pending'),
      inProgressCount: _countStatus(reports, 'in progress'),
      resolvedCount: _countStatus(reports, 'resolved'),
      areaStatistics: areaStatistics,
      unassignedAreaCount: unassignedAreaCount,
    );
  }
}
