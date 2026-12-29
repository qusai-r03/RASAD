import 'dart:convert';

import 'package:city_issue_reporter/features/alerts/citizen_alerts.dart';
import 'package:city_issue_reporter/features/saved_places/screens/saved_place_editor_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const id = 'Abc12345678901234567';
  final event = 'a' * 64;
  const draft = SavedPlaceDraft(
    name: 'منزلي',
    address: 'إربد',
    latitude: 32.55,
    longitude: 35.85,
    alertsEnabled: true,
  );
  final place = {
    'name': draft.name,
    'address': draft.address,
    'latitude': draft.latitude,
    'longitude': draft.longitude,
    'alertsEnabled': true,
  };
  http.Response reply(Object data, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(data)), status);

  CitizenAlerts api(
    http.Response Function(http.Request) handle, {
    bool Function()? active,
  }) => CitizenAlerts(
    active: active ?? () => true,
    token: () async => 'test-token',
    client: MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.url.scheme, 'https');
      return handle(request);
    }),
  );

  test('places round-trip with only the five editable fields', () async {
    final calls = <String>[];
    final places = ApiSavedPlaces(
      api((r) {
        calls.add('${r.method} ${r.url.path}');
        if (r.method == 'GET') {
          return reply({
            'items': [
              {'id': id, ...place},
            ],
          });
        }
        if (r.method != 'DELETE') {
          expect(jsonDecode(utf8.decode(r.bodyBytes)), place);
        }
        return reply({'id': id}, r.method == 'POST' ? 201 : 200);
      }),
    );
    await places.add(draft);
    expect((await places.load()).single.data.name, draft.name);
    await places.update(id, draft);
    await places.delete(id);
    expect(calls, [
      'POST /me/saved-places',
      'GET /me/saved-places',
      'PUT /me/saved-places/$id',
      'DELETE /me/saved-places/$id',
    ]);
  });

  test('settings preserve both switches', () async {
    final client = api((r) {
      expect(r.url.path, '/me/notification-settings');
      if (r.method == 'GET') {
        return reply({'reportUpdates': true, 'nearbyAlerts': false});
      }
      expect(r.method, 'PUT');
      return reply(jsonDecode(r.body));
    });
    expect((await client.settings()).nearbyAlerts, isFalse);
    const updated = (reportUpdates: false, nearbyAlerts: true);
    expect(await client.settings(updated), updated);
  });

  test(
    'inbox follows opaque cursors and marks the selected item read',
    () async {
      var calls = 0;
      final inbox = ApiNotifications(
        api((r) {
          calls++;
          if (r.method == 'PATCH') {
            expect(r.url.path, '/me/notifications/$event/read');
            expect(r.bodyBytes, isEmpty);
            return reply({'id': event, 'isRead': true});
          }
          expect(r.url.path, '/me/notifications');
          if (calls == 2) {
            expect(r.url.queryParameters['after'], event);
            return reply({'items': [], 'next': null});
          }
          return reply({
            'items': [
              {
                'id': event,
                'reportId': 'abc',
                'type': 'nearbyReport',
                'createdAt': '2026-12-29T10:00:00Z',
                'isRead': false,
              },
            ],
            'next': event,
          });
        }),
        arabic: true,
      );
      final item = (await inbox.load()).single;
      expect(item.title, 'بلاغ قريب');
      await inbox.markAsRead(item.id);
      expect(calls, 3);
    },
  );

  test('rejects stale session responses', () async {
    var current = true;
    final places = ApiSavedPlaces(
      api((r) {
        current = false;
        return reply({'items': []});
      }, active: () => current),
    );
    await expectLater(places.load(), throwsStateError);
  });

  test('invalid ids never reach the server', () async {
    final client = api((r) => fail('Unexpected network call'));
    await expectLater(
      ApiSavedPlaces(client).delete('../me'),
      throwsFormatException,
    );
    await expectLater(
      ApiNotifications(client, arabic: false).markAsRead('bad'),
      throwsFormatException,
    );
  });

  test('API failures and place limit conflicts propagate to the UI', () async {
    final places = ApiSavedPlaces(
      api((r) => reply({}, r.method == 'POST' ? 409 : 503)),
    );
    await expectLater(places.load(), throwsStateError);
    await expectLater(places.add(draft), throwsStateError);
  });
}
