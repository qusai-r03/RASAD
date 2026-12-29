import 'package:city_issue_reporter/core/services/notification_destination.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('generic push opens the authenticated inbox only', () {
    expect(notificationDestination({'type': 'inbox'}), '/notifications');
    expect(
      notificationDestination({
        'type': 'inbox',
        'reportId': '../other',
        'destination': '/admin',
      }),
      '/notifications',
    );
  });

  test('backend alert types match the corresponding push routes', () {
    const aliases = {
      'nearbyReport': 'nearby_alert',
      'reportStatus': 'report_update',
    };
    for (final pair in aliases.entries) {
      expect(
        notificationDestination({'type': pair.key, 'reportId': 'r1'}),
        notificationDestination({'type': pair.value, 'reportId': 'r1'}),
      );
      expect(
        notificationDestination({'type': pair.key, 'reportId': '../other'}),
        isNull,
      );
    }
  });

  test('nearby alerts open the selected report on the map', () {
    final location = notificationDestination({
      'type': 'nearby_alert',
      'reportId': 'report-12',
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/map');
    expect(uri.queryParameters['reportId'], 'report-12');
  });

  test('status updates open report details', () {
    expect(
      notificationDestination({'type': 'report_update', 'reportId': 'abc123'}),
      '/reports/abc123',
    );
  });

  test('report IDs are safely encoded in route targets', () {
    const reportId = 'report+id?#&';

    final details = Uri.parse(
      notificationDestination({'type': 'report_update', 'reportId': reportId})!,
    );
    expect(details.pathSegments, ['reports', reportId]);

    final nearby = Uri.parse(
      notificationDestination({'type': 'nearby_alert', 'reportId': reportId})!,
    );
    expect(nearby.path, '/map');
    expect(nearby.queryParameters['reportId'], reportId);
  });

  test('malformed report IDs are rejected for every notification route', () {
    final invalidIds = [
      '',
      ' ',
      ' report',
      '.',
      '..',
      'report/other',
      'x' * 1501,
    ];

    for (final reportId in invalidIds) {
      expect(
        notificationDestination({
          'type': 'report_update',
          'reportId': reportId,
        }),
        isNull,
      );
      expect(
        notificationDestination({'type': 'nearby_alert', 'reportId': reportId}),
        isNull,
      );
    }

    expect(
      notificationDestination({'type': 'report_update', 'reportId': 12}),
      isNull,
    );
  });

  test('unrecognized or incomplete notifications have no destination', () {
    expect(notificationDestination({}), isNull);
    expect(notificationDestination({'type': 'nearby_alert'}), isNull);
    expect(
      notificationDestination({'type': 'other', 'reportId': 'abc123'}),
      isNull,
    );
  });

  test('route is derived from validated fields, not optional payload data', () {
    expect(
      notificationDestination({
        'type': 'report_update',
        'reportId': 'abc123',
        'destination': '/admin',
        'notificationId': 'notification-1',
        'additionalData': {'screen': '/admin'},
      }),
      '/reports/abc123',
    );
  });
}
