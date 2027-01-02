import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

import '../../../models/report_model.dart';
import 'report_gps_mini_map.dart';

/// Read-only geographic assignment from the stored report.
/// Never derives a city from the legacy municipality or changes original GPS.
class ReportGeographicDetails extends StatelessWidget {
  final ReportModel report;

  final bool showMaps;
  final bool showTiles;

  const ReportGeographicDetails({
    super.key,
    required this.report,
    this.showMaps = false,
    this.showTiles = true,
  });

  String? _validId(String? value) =>
      value == null || value.isEmpty || value.trim() != value ? null : value;

  String _displayName(String? name, String id) {
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? id : trimmed;
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            '$label:',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cityId = _validId(report.cityId);
    final areaId = _validId(report.areaId);
    final officialAreaId = _validId(report.officialAreaId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.bi('الموقع', 'Location'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _row(
                  context.bi('المدينة', 'City'),
                  cityId == null
                      ? context.bi('لم تحدد المدينة', 'City not assigned')
                      : context.cityLabel(
                          _displayName(report.cityName, cityId),
                        ),
                ),
                _row(
                  report.hasOfficialLocation
                      ? context.bi('المنطقة الأصلية', 'Original area')
                      : context.bi('المنطقة', 'Area'),
                  cityId == null || areaId == null
                      ? context.bi('لم تحدد المنطقة', 'Area not assigned')
                      : _displayName(report.areaName, areaId),
                ),
                if (cityId == null)
                  Text(
                    context.bi(
                      'لا يتوفر تحديد معتمد للمدينة.',
                      'Verified city assignment is not available.',
                    ),
                  ),
                const Divider(),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    context.bi('الإحداثيات الأصلية', 'Original GPS'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (showMaps) ...[
                  const SizedBox(height: 12),
                  ReportGpsMiniMap(
                    key: const Key('original-gps-map'),
                    latitude: report.latitude,
                    longitude: report.longitude,
                    showTiles: showTiles,
                  ),
                ] else ...[
                  _row(
                    context.bi('خط العرض', 'Latitude'),
                    report.latitude.toString(),
                  ),
                  _row(
                    context.bi('خط الطول', 'Longitude'),
                    report.longitude.toString(),
                  ),
                ],
                if (report.hasOfficialLocation) ...[
                  const Divider(),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      context.bi('الإحداثيات المعتمدة', 'Official GPS'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (showMaps) ...[
                    const SizedBox(height: 12),
                    ReportGpsMiniMap(
                      key: const Key('official-gps-map'),
                      latitude: report.officialLatitude,
                      longitude: report.officialLongitude,
                      showTiles: showTiles,
                    ),
                  ] else ...[
                    _row(
                      context.bi('خط العرض', 'Latitude'),
                      report.officialLatitude.toString(),
                    ),
                    _row(
                      context.bi('خط الطول', 'Longitude'),
                      report.officialLongitude.toString(),
                    ),
                  ],
                  _row(
                    context.bi('المنطقة المعتمدة', 'Official area'),
                    cityId == null || officialAreaId == null
                        ? context.bi(
                            'لم تحدد المنطقة المصححة',
                            'Corrected area not assigned',
                          )
                        : _displayName(report.officialAreaName, officialAreaId),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
