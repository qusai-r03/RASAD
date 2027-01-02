import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/config/city_runtime.dart';
import '../../core/l10n/city_names.dart';
import '../../core/services/report_submission_service.dart';
import '../../models/report_categories.dart';

const statusLabels = {
  'pending': 'قيد الانتظار',
  'in_progress': 'قيد الإصلاح',
  'resolved': 'تم الإنجاز',
};
const statusColors = {
  'pending': Colors.red,
  'in_progress': Colors.yellow,
  'resolved': Colors.green,
};

// The ID is a Firestore document ID, not a private report-detail route.
bool isValidMapReportId(String id) =>
    id.isNotEmpty &&
    id == id.trim() &&
    id != '.' &&
    id != '..' &&
    !id.contains('/') &&
    utf8.encode(id).length <= 1500;

/// Navigation target for a nearby alert; use only after session restoration.
String reportMapLocation(String reportId) {
  if (!isValidMapReportId(reportId)) {
    throw ArgumentError.value(reportId, 'reportId', 'Invalid map report ID');
  }
  return Uri(path: '/map', queryParameters: {'reportId': reportId}).toString();
}

/// Accept one valid target; malformed or duplicate parameters open the map.
String? mapTargetReportId(Uri uri) {
  final values = uri.queryParametersAll['reportId'];
  if (uri.path != '/map' || values == null || values.length != 1) return null;
  final id = values.single;
  return isValidMapReportId(id) ? id : null;
}

class MapPin {
  final String id, status, category, city, area, date;
  final LatLng point;
  const MapPin._(
    this.id,
    this.status,
    this.category,
    this.city,
    this.area,
    this.date,
    this.point,
  );

  static MapPin? parse(dynamic row) {
    if (row is! Map || row['reviewStatus'] != 'approved') return null;
    final id = row['reportId'],
        status = row['status'],
        lat = row['latitude'],
        lon = row['longitude'];
    if (id is! String ||
        !isValidMapReportId(id) ||
        status is! String ||
        !statusLabels.containsKey(status) ||
        lat is! num ||
        lon is! num ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      return null;
    }
    String field(String name) =>
        row[name] is String ? (row[name] as String).trim() : '';
    final category = field('officialCategory');
    return MapPin._(
      id,
      status,
      ReportCategories.readable.contains(category) ? category : '',
      field('cityName'),
      field('areaName'),
      field('date'),
      LatLng(lat.toDouble(), lon.toDouble()),
    );
  }

  bool matches(Set<String> statuses, Set<String> categories, String query) =>
      statuses.contains(status) &&
      (categories.isEmpty || categories.contains(category)) &&
      (matchesCity(city, query) ||
          [
            area,
            ReportCategories.label(category),
            statusLabels[status]!,
            category,
            id,
          ].any((v) => normalizeSearch(v).contains(normalizeSearch(query))));
}

Future<List<MapPin>> readMapPages(
  Future<Map<String, dynamic>> Function(String?) fetch,
) async {
  final pins = <String, MapPin>{};
  final cursors = <String>{};
  String? cursor;
  do {
    final page = await fetch(cursor);
    for (final item in page['items'] as List) {
      final pin = MapPin.parse(item);
      if (pin != null) pins[pin.id] = pin;
    }
    cursor = page['next'] as String?;
    if (cursor != null && (cursor.isEmpty || !cursors.add(cursor))) {
      throw const FormatException('Invalid cursor');
    }
  } while (cursor != null);
  return pins.values.toList();
}

Future<List<MapPin>> loadMap(String viewerId, http.Client client) async {
  const base = CityRuntime.apiBaseUrl;
  final endpoint = submissionEndpoint(
    emulator: CityRuntime.useEmulators,
    baseUrl: base,
  ).resolve('map');
  final user = FirebaseAuth.instance.currentUser;
  if (user == null || user.uid != viewerId) throw StateError('Session changed');
  final token = await user.getIdToken();
  if (token == null || token.isEmpty) throw StateError('Missing token');
  return readMapPages((cursor) async {
    final uri = cursor == null
        ? endpoint
        : endpoint.replace(queryParameters: {'after': cursor});
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token';
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200 ||
        FirebaseAuth.instance.currentUser?.uid != viewerId) {
      throw StateError('Map unavailable');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  });
}

String localizedMapStatus(BuildContext context, String status) {
  if (Localizations.localeOf(context).languageCode == 'ar') {
    return statusLabels[status] ?? status;
  }

  return switch (status) {
    'pending' => 'Pending',
    'in_progress' => 'In progress',
    'resolved' => 'Resolved',
    _ => status,
  };
}

Map<String, String> localizedMapStatusLabels(BuildContext context) {
  return {
    for (final status in statusLabels.keys)
      status: localizedMapStatus(context, status),
  };
}
