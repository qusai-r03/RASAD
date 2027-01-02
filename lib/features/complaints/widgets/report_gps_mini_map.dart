import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/l10n/ui_language.dart';
import '../../../core/theme/app_theme.dart';

class ReportGpsMiniMap extends StatelessWidget {
  final double? latitude;
  final double? longitude;
  final bool showTiles;
  final double height;

  const ReportGpsMiniMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.showTiles = true,
    this.height = 180,
  });

  bool _valid(double? value, double limit) =>
      value != null && value.isFinite && value.abs() <= limit;

  @override
  Widget build(BuildContext context) {
    if (!_valid(latitude, 90) || !_valid(longitude, 180)) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          context.bi(
            'لا تتوفر إحداثيات صالحة لعرض الموقع',
            'No valid coordinates are available',
          ),
          textAlign: TextAlign.center,
        ),
      );
    }

    final point = LatLng(latitude!, longitude!);

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          children: [
            FlutterMap(
              key: ValueKey('${point.latitude}_${point.longitude}'),
              options: MapOptions(
                initialCenter: point,
                initialZoom: 16,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                if (showTiles)
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.rasd.city_issue_reporter',
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 45,
                      height: 45,
                      child: const Icon(
                        Icons.location_on,
                        size: 42,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (showTiles)
              const Positioned(
                bottom: 0,
                left: 0,
                child: ColoredBox(
                  color: Colors.white,
                  child: Text(
                    '© OpenStreetMap contributors',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
