import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// A one-time foreground fix. Never write the viewer's position to a profile.
Future<LatLng?> viewerPosition() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 10),
      ),
    );
    if (position.latitude.abs() <= 90 && position.longitude.abs() <= 180) {
      return LatLng(position.latitude, position.longitude);
    }
  } catch (_) {
    // Keep manual browsing available when the device cannot provide a fix.
  }
  return null;
}

Future<String?> viewerCity(LatLng point) async {
  try {
    final addresses = await Geocoding()
        .placemarkFromCoordinates(point.latitude, point.longitude)
        .timeout(const Duration(seconds: 4));
    return addresses.firstOrNull?.locality?.trim();
  } catch (_) {
    // City is a display label only. Distance works without reverse geocoding.
    return null;
  }
}
