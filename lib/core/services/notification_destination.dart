import '../../features/map/shared_map.dart';

/// Resolve the two notification types agreed with the backend to app routes.
String? notificationDestination(Map<String, dynamic> data) {
  final reportId = data['reportId'];
  if (reportId is! String || !isValidMapReportId(reportId)) {
    return null;
  }
  switch (data['type']) {
    case 'nearby_alert':
      return reportMapLocation(reportId);
    case 'report_update':
      return Uri(pathSegments: ['', 'reports', reportId]).toString();
    default:
      return null;
  }
}
