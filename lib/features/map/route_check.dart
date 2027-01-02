import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'shared_map.dart';

const routeCheckEnabled = bool.fromEnvironment(
  'ENABLE_ROUTE_CHECK',
  defaultValue: true,
);
const hostedRoutingEnabled = bool.fromEnvironment(
  'ENABLE_HOSTED_ROUTING',
  defaultValue: true,
);
const routingBase = String.fromEnvironment('RASD_ROUTING_URL');
const corridorMetres = 50.0;
const _earth = 6371008.8;
const _rad = math.pi / 180;

bool validPoint(LatLng p) =>
    p.latitude.isFinite &&
    p.longitude.isFinite &&
    p.latitude.abs() <= 90 &&
    p.longitude.abs() <= 180;

double _angle(LatLng a, LatLng b) {
  final dy = math.sin((b.latitude - a.latitude) * _rad / 2);
  final dx = math.sin((b.longitude - a.longitude) * _rad / 2);
  final h =
      dy * dy +
      math.cos(a.latitude * _rad) * math.cos(b.latitude * _rad) * dx * dx;
  return 2 * math.asin(math.sqrt(h.clamp(0, 1)));
}

double _bearing(LatLng a, LatLng b) {
  final x = a.latitude * _rad,
      y = b.latitude * _rad,
      d = (b.longitude - a.longitude) * _rad;
  return math.atan2(
    math.sin(d) * math.cos(y),
    math.cos(x) * math.sin(y) - math.sin(x) * math.cos(y) * math.cos(d),
  );
}

// Project onto the finite great-circle arc, including both end caps.
double segmentMetres(LatLng p, LatLng a, LatLng b) {
  final length = _angle(a, b), ap = _angle(a, p);
  if (length == 0) return ap * _earth;
  final delta = _bearing(a, p) - _bearing(a, b);
  final along = math.atan2(math.sin(ap) * math.cos(delta), math.cos(ap));
  if (along < 0 || along > length) return math.min(ap, _angle(b, p)) * _earth;
  return _earth *
      math.asin((math.sin(ap) * math.sin(delta)).clamp(-1, 1)).abs();
}

typedef NearbyIssue = ({MapPin pin, double metres});
typedef CheckedRoute = ({
  List<LatLng> points,
  List<NearbyIssue> issues,
  double length,
});
typedef CheckInput = ({List<List<LatLng>> routes, List<MapPin> pins});

List<CheckedRoute> checkRoutes(CheckInput input) {
  final active = {
    for (final p in input.pins)
      if (p.status == 'pending' || p.status == 'in_progress') p.id: p,
  };
  return input.routes.map((points) {
    if (points.length < 2 || !points.every(validPoint)) {
      throw const FormatException('Invalid geometry');
    }
    final matches = <String, NearbyIssue>{};
    var length = 0.0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final segment = _angle(a, b) * _earth;
      if (segment == 0) continue;
      length += segment;
      // Triangle inequality bounds the latitude of any qualifying point.
      final span = (segment + corridorMetres) / (_earth * _rad) + 1e-10;
      for (final pin in active.values) {
        if ((pin.point.latitude - a.latitude).abs() > span) continue;
        final d = segmentMetres(pin.point, a, b);
        if (d <= corridorMetres + 1e-7 &&
            d < (matches[pin.id]?.metres ?? double.infinity)) {
          matches[pin.id] = (pin: pin, metres: d);
        }
      }
    }
    if (length < 1) throw const FormatException('Empty path');
    final issues = matches.values.toList()
      ..sort((a, b) {
        final byDistance = a.metres.compareTo(b.metres);
        return byDistance != 0 ? byDistance : a.pin.id.compareTo(b.pin.id);
      });
    return (points: points, issues: issues, length: length);
  }).toList();
}

Uri routingUri(String base, LatLng from, LatLng to) {
  final origin = Uri.parse(base);
  if (origin.scheme != 'https' ||
      origin.host.isEmpty ||
      origin.userInfo.isNotEmpty ||
      origin.hasQuery ||
      origin.hasFragment ||
      !validPoint(from) ||
      !validPoint(to)) {
    throw const FormatException('Invalid routing configuration');
  }
  String pair(LatLng p) =>
      '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';
  final prefix = origin.path.replaceFirst(RegExp(r'/+$'), '');
  return origin.replace(
    path: '$prefix/route/v1/driving/${pair(from)};${pair(to)}',
    queryParameters: {
      'overview': 'full',
      'geometries': 'geojson',
      'alternatives': 'true',
      'steps': 'false',
      'radiuses': '100;100',
    },
  );
}

Future<List<List<LatLng>>> drivingRoutes(http.Client client, Uri uri) async {
  final request = http.Request('GET', uri)..followRedirects = false;
  final response = await client
      .send(request)
      .then(http.Response.fromStream)
      .timeout(const Duration(seconds: 15));
  return _decodeRoutes(response);
}

Future<List<List<LatLng>>> hostedDrivingRoutes(
  http.Client client,
  Uri endpoint,
  String token,
  LatLng from,
  LatLng to,
) async {
  if (token.isEmpty || !validPoint(from) || !validPoint(to)) {
    throw const FormatException('Invalid route request');
  }
  final request = http.Request('POST', endpoint)
    ..followRedirects = false
    ..headers['Authorization'] = 'Bearer $token'
    ..headers['Content-Type'] = 'application/json'
    ..body = jsonEncode({
      'start_latitude': from.latitude,
      'start_longitude': from.longitude,
      'end_latitude': to.latitude,
      'end_longitude': to.longitude,
    });
  final response = await client
      .send(request)
      .then(http.Response.fromStream)
      .timeout(const Duration(seconds: 25));
  if (response.statusCode == 429) {
    throw const RoutingQuotaException();
  }
  return _decodeRoutes(response);
}

class RoutingQuotaException implements Exception {
  const RoutingQuotaException();
}

List<List<LatLng>> _decodeRoutes(http.Response response) {
  if (response.statusCode != 200) {
    throw const FormatException('Routing unavailable');
  }
  final data = jsonDecode(utf8.decode(response.bodyBytes));
  if (data is! Map ||
      data['code'] != 'Ok' ||
      data['routes'] is! List ||
      (data['routes'] as List).isEmpty) {
    throw const FormatException('No route');
  }
  final output = <List<LatLng>>[];
  for (final route in (data['routes'] as List).take(2)) {
    final geometry = route['geometry'];
    if (geometry['type'] != 'LineString') {
      throw const FormatException('Invalid geometry');
    }
    final points = (geometry['coordinates'] as List).map((pair) {
      if (pair is! List ||
          pair.length < 2 ||
          pair[0] is! num ||
          pair[1] is! num) {
        throw const FormatException('Invalid position');
      }
      final point = LatLng(
        (pair[1] as num).toDouble(),
        (pair[0] as num).toDouble(),
      );
      if (!validPoint(point)) throw const FormatException('Invalid position');
      return point;
    }).toList();
    if (points.length < 2) throw const FormatException('No geometry');
    output.add(points);
  }
  return output;
}
