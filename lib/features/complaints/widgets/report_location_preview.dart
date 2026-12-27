import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/l10n/ui_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/report_model.dart';
import '../../map/shared_map.dart';
import 'report_geographic_details.dart';

class ReportLocationPreview extends StatelessWidget {
  final ReportModel report;
  final bool showTiles;

  const ReportLocationPreview({
    super.key,
    required this.report,
    this.showTiles = true,
  });

  bool _validCoordinate(double? value, double limit) {
    return value != null && value.isFinite && value.abs() <= limit;
  }

  LatLng? get location {
    final officialExists =
        report.officialLatitude != null || report.officialLongitude != null;

    final latitude = officialExists ? report.officialLatitude : report.latitude;

    final longitude = officialExists
        ? report.officialLongitude
        : report.longitude;

    if (!_validCoordinate(latitude, 90) || !_validCoordinate(longitude, 180)) {
      return null;
    }

    return LatLng(latitude!, longitude!);
  }

  void _openMap(BuildContext context) {
    if (report.reviewStatus != 'approved') return;

    try {
      context.go(reportMapLocation(report.reportId));
    } on ArgumentError {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'تعذر فتح موقع البلاغ',
              'Unable to open report location',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final point = location;

    final city = report.cityName == null
        ? null
        : context.cityLabel(report.cityName);
    final area = report.effectiveAreaName?.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: AppDecor.card(),
          child: Row(
            children: [
              const CircleAvatar(
                backgroundColor: AppColors.primarySoft,
                child: Icon(
                  Icons.location_on_outlined,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      city != null && city.isNotEmpty
                          ? city
                          : context.bi('مدينة غير محددة', 'City not assigned'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      area != null && area.isNotEmpty
                          ? area
                          : context.bi(
                              'المنطقة غير محددة',
                              'Area not assigned',
                            ),
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        if (point == null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.bi(
                'لا تتوفر إحداثيات صالحة لعرض الموقع',
                'No valid coordinates are available',
              ),
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 210,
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
          ),

          const SizedBox(height: 12),

          Text(
            report.hasOfficialLocation
                ? context.bi(
                    'الموقع الرسمي المصحح',
                    'Corrected official location',
                  )
                : report.reviewStatus == 'approved'
                ? context.bi('موقع البلاغ المعتمد', 'Approved report location')
                : context.bi(
                    'الموقع الأصلي — لم يعتمد بعد',
                    'Original location - not yet approved',
                  ),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted),
          ),

          const SizedBox(height: 12),

          if (report.reviewStatus == 'approved')
            OutlinedButton.icon(
              onPressed: () => _openMap(context),
              icon: const Icon(Icons.map_outlined),
              label: Text(
                context.bi('فتح الموقع على الخريطة', 'Open location on map'),
              ),
            ),
        ],

        const SizedBox(height: 8),

        ExpansionTile(
          title: Text(
            context.bi('بيانات الموقع والإحداثيات', 'Location and GPS details'),
          ),
          leading: const Icon(Icons.gps_fixed),
          children: [ReportGeographicDetails(report: report)],
        ),
      ],
    );
  }
}
