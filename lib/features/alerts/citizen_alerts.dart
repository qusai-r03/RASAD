import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../../core/config/city_runtime.dart';
import '../../core/services/role_service.dart';
import '../../models/user_role.dart';
import '../map/shared_map.dart';
import '../notifications/screens/notifications_page.dart';
import '../notifications/screens/notifications_screen.dart';
import '../saved_places/screens/saved_place_editor_screen.dart';
import '../saved_places/screens/saved_places_page.dart';

typedef AlertPreferences = ({bool nearbyAlerts, bool reportUpdates});
typedef _Json = Map<String, dynamic>;

class CitizenAlerts {
  final Future<String?> Function() token;
  final bool Function() active;
  final http.Client? client;

  CitizenAlerts({required this.token, required this.active, this.client});

  factory CitizenAlerts.forUser(RoleService roles, String uid) {
    final session = roles.getCurrentUser();
    return CitizenAlerts(
      active: () =>
          !CityRuntime.useEmulators &&
          !roles.isRestoringSession &&
          session?.role == UserRole.citizen &&
          session?.id == uid &&
          identical(session, roles.getCurrentUser()) &&
          FirebaseAuth.instance.currentUser?.uid == uid,
      token: () => FirebaseAuth.instance.currentUser!.getIdToken(),
    );
  }

  void _check() {
    if (!active()) throw StateError('Inactive citizen session');
  }

  Future<_Json> _request(
    String method,
    String path, {
    _Json? body,
    Map<String, String>? query,
  }) async {
    _check();
    const base = CityRuntime.apiBaseUrl;
    if (!CityRuntime.isValidBackendUrl(base)) {
      throw StateError('Invalid alerts API configuration');
    }
    final uri = Uri.parse('${base.replaceFirst(RegExp(r'/+$'), '')}/me/$path')
        .replace(queryParameters: query);
    final bearer = await token();
    _check();
    if (bearer == null || bearer.isEmpty) throw StateError('Missing token');
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $bearer';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    final transport = client ?? http.Client();
    try {
      final response = await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 35));
      _check();
      if (response.statusCode != (method == 'POST' ? 201 : 200)) {
        throw StateError('Alerts request failed (${response.statusCode})');
      }
      return jsonDecode(utf8.decode(response.bodyBytes)) as _Json;
    } finally {
      if (client == null) transport.close();
    }
  }

  Future<AlertPreferences> settings([AlertPreferences? value]) async {
    final data = await _request(
      value == null ? 'GET' : 'PUT',
      'notification-settings',
      body: value == null
          ? null
          : {
              'nearbyAlerts': value.nearbyAlerts,
              'reportUpdates': value.reportUpdates,
            },
    );
    return (
      nearbyAlerts: data['nearbyAlerts'] as bool,
      reportUpdates: data['reportUpdates'] as bool,
    );
  }
}

String _id(Object? value, RegExp pattern) {
  if (value is! String || !pattern.hasMatch(value)) {
    throw const FormatException('Invalid resource ID');
  }
  return value;
}

final _place = RegExp(r'^[A-Za-z0-9]{20}$');
final _event = RegExp(r'^[a-f0-9]{64}$');

class ApiSavedPlaces implements SavedPlacesRepository {
  final CitizenAlerts api;
  ApiSavedPlaces(this.api);

  @override
  Future<List<SavedPlaceRecord>> load() async {
    final result = await api._request('GET', 'saved-places');
    return [
      for (final row in (result['items'] as List).cast<_Json>())
        SavedPlaceRecord(
          id: _id(row['id'], _place),
          data: SavedPlaceDraft(
            name: row['name'] as String,
            address: row['address'] as String,
            latitude: (row['latitude'] as num).toDouble(),
            longitude: (row['longitude'] as num).toDouble(),
            alertsEnabled: row['alertsEnabled'] as bool,
          ),
        ),
    ];
  }

  Future<void> _write(String method, String? id, SavedPlaceDraft? draft) async {
    final path = id == null
        ? 'saved-places'
        : 'saved-places/${_id(id, _place)}';
    final result = await api._request(
      method,
      path,
      body: draft == null
          ? null
          : {
              'name': draft.name.trim(),
              'address': draft.address.trim(),
              'latitude': draft.latitude,
              'longitude': draft.longitude,
              'alertsEnabled': draft.alertsEnabled,
            },
    );
    final saved = _id(result['id'], _place);
    if (id != null && saved != id) throw const FormatException('Wrong place');
  }

  @override
  Future<void> add(SavedPlaceDraft draft) => _write('POST', null, draft);

  @override
  Future<void> update(String id, SavedPlaceDraft draft) =>
      _write('PUT', id, draft);

  @override
  Future<void> delete(String id) => _write('DELETE', id, null);
}

class ApiNotifications implements NotificationsRepository {
  final CitizenAlerts api;
  final bool arabic;
  ApiNotifications(this.api, {required this.arabic});

  static const _messages = {
    'approved': 'تمت الموافقة على بلاغك.',
    'rejected': 'تم رفض بلاغك.',
    'in_progress': 'بدأ العمل على إصلاح المشكلة.',
    'resolved': 'تم حل المشكلة.',
    'reopened': 'أُعيد فتح بلاغك.',
  };

  RasdNotificationViewData _parse(_Json row) {
    final type = RasdNotificationType.values.byName(row['type'] as String);
    final nearby = type == RasdNotificationType.nearbyReport;
    final reportId = row['reportId'] as String;
    if (!isValidMapReportId(reportId)) {
      throw const FormatException('Invalid report');
    }
    return RasdNotificationViewData(
      id: _id(row['id'], _event),
      type: type,
      reportId: reportId,
      title: arabic
          ? (nearby ? 'بلاغ قريب' : 'تحديث البلاغ')
          : row['title'] as String,
      message: arabic
          ? (nearby
                ? 'تم اعتماد بلاغ قريب من أحد أماكنك المحفوظة.'
                : _messages[row['state']] ?? 'تم تحديث بلاغك.')
          : row['message'] as String,
      createdAt: DateTime.parse(row['createdAt'] as String).toLocal(),
      isRead: row['isRead'] as bool,
    );
  }

  @override
  Future<List<RasdNotificationViewData>> load() async {
    final items = <String, RasdNotificationViewData>{};
    final cursors = <String>{};
    String? after;
    while (true) {
      final page = await api._request(
        'GET',
        'notifications',
        query: {'limit': '100', if (after != null) 'after': after},
      );
      for (final row in (page['items'] as List).cast<_Json>()) {
        final item = _parse(row);
        items[item.id] = item;
      }
      if (page['next'] == null) return items.values.toList();
      after = _id(page['next'], _event);
      if (!cursors.add(after)) throw const FormatException('Repeated cursor');
    }
  }

  @override
  Future<void> markAsRead(String notificationId) async {
    final id = _id(notificationId, _event);
    final result = await api._request('PATCH', 'notifications/$id/read');
    if (result['isRead'] != true || result['id'] != id) {
      throw const FormatException('Invalid read response');
    }
  }
}
