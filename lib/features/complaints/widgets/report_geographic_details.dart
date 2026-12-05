import 'package:flutter/material.dart';

import '../../../models/report_model.dart';

/// Read-only geographic assignment from the stored report.
/// Never derives a city from the legacy municipality or changes original GPS.
class ReportGeographicDetails extends StatelessWidget {
  final ReportModel report;

  const ReportGeographicDetails({super.key, required this.report});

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
          child: Text('$label:', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cityId = _validId(report.cityId);
    final areaId = _validId(report.areaId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Location', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _row('City', cityId == null ? 'City not assigned' : _displayName(report.cityName, cityId)),
                _row('Area', cityId == null || areaId == null
                    ? 'Area not assigned' : _displayName(report.areaName, areaId)),
                if (cityId == null)
                  const Text('Verified city assignment is not available.'),
                const Divider(),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Original GPS', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                _row('Latitude', report.latitude.toString()),
                _row('Longitude', report.longitude.toString()),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
