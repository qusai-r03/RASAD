import '../../features/map/shared_map.dart';

/// Resolve the notification types currently handled by the app to routes.
String? notificationDestination(Map<String, dynamic> data) {
  if (data['type'] == 'inbox') return '/notifications';
  final reportId = data['reportId'];
  if (reportId is! String || !isValidMapReportId(reportId)) {
    return null;
  }
  switch (data['type']) {
    case 'nearbyReport':
    case 'nearby_alert':
      return reportMapLocation(reportId);
    case 'reportStatus':
    case 'report_update':
      return Uri(pathSegments: ['', 'reports', reportId]).toString();
    default:
      return null;
  }
}
