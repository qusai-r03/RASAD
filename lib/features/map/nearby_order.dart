import 'package:latlong2/latlong.dart';

/// Keep every city in the list, including reports across a municipal boundary.
List<({T pin, double? metres})> byDistance<T>(
  Iterable<T> pins,
  LatLng? origin,
  LatLng Function(T) point,
  String Function(T) date,
) {
  final rows = [
    for (final pin in pins)
      (
        pin: pin,
        metres: origin == null
            ? null
            : const DistanceHaversine()(origin, point(pin)),
      ),
  ];
  rows.sort((a, b) {
    final distance = (a.metres ?? 0).compareTo(b.metres ?? 0);
    return distance != 0 ? distance : date(b.pin).compareTo(date(a.pin));
  });
  return rows;
}
