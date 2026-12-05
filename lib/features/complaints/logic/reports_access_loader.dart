import '../../../models/report_model.dart';
import '../../../models/user_role.dart';

/// Chooses one query path; does not provide server authorization.
/// Firestore rules remain the authoritative access boundary.
class ReportsAccessLoader {
  final Future<List<ReportModel>> Function(String) getCitizenReports;
  final Future<String> Function(String) getEmployeeCityId;
  final Future<List<ReportModel>> Function(String) getEmployeeReports;
  final Future<String> Function(String) getLegacyMunicipalityId;
  final Future<List<ReportModel>> Function(String) getLegacyReports;

  const ReportsAccessLoader({
    required this.getCitizenReports,
    required this.getEmployeeCityId,
    required this.getEmployeeReports,
    required this.getLegacyMunicipalityId,
    required this.getLegacyReports,
  });

  static bool cityPreviewEnabled({
    required bool useEmulators,
    required bool cityRequested,
  }) => useEmulators && cityRequested;

  Future<List<ReportModel>> load({
    required String userId,
    required UserRole role,
    required bool useCity,
  }) async {
    if (userId.trim().isEmpty) {
      throw ArgumentError('User ID is required.');
    }
    switch (role) {
      case UserRole.citizen:
        return getCitizenReports(userId);
      case UserRole.employee:
        if (useCity) {
          final cityId = await getEmployeeCityId(userId);
          return getEmployeeReports(cityId);
        }
        final municipalityId = await getLegacyMunicipalityId(userId);
        return getLegacyReports(municipalityId);
    }
  }
}
