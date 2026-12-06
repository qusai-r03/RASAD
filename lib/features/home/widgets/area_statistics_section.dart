import 'package:flutter/material.dart';

import '../../../core/services/city_employee_home_service.dart';

class AreaStatistic {
  final String areaId;
  final String areaName;

  final int reportCount;
  final int awaitingReviewCount;
  final int pendingCount;
  final int inProgressCount;
  final int resolvedCount;
  final int rejectedCount;

  final String topCategory;
  final int topCategoryCount;

  const AreaStatistic({
    required this.areaId,
    required this.areaName,
    required this.reportCount,
    required this.awaitingReviewCount,
    required this.pendingCount,
    required this.inProgressCount,
    required this.resolvedCount,
    required this.rejectedCount,
    required this.topCategory,
    required this.topCategoryCount,
  });
}

class AreaStatisticsSection extends StatelessWidget {
  final List<AreaStatistic> statistics;
  final String overallTopCategory;
  final int overallTopCategoryCount;
  final int unassignedAreaCount;

  const AreaStatisticsSection({
    super.key,
    required this.statistics,
    this.overallTopCategory = '',
    this.overallTopCategoryCount = 0,
    this.unassignedAreaCount = 0,
  });

  static String _categoryLabel(String category) {
    switch (category) {
      case 'pothole':
        return 'حفر الطرق';
      case 'garbage':
        return 'النفايات';
      case 'street_light':
        return 'إنارة الشوارع';
      case 'water_leak':
        return 'تسرب المياه';
      default:
        return category;
    }
  }

  // Only approved official categories are provided
  // to this method by the ReportModel getter.
  static MapEntry<String, int> _topCategory(Iterable<String> categories) {
    final counts = <String, int>{};

    for (final category in categories) {
      counts.update(category, (count) => count + 1, ifAbsent: () => 1);
    }

    if (counts.isEmpty) {
      return const MapEntry('لا يوجد', 0);
    }

    final entries = counts.entries.toList()
      ..sort((a, b) {
        final comparison = b.value.compareTo(a.value);

        return comparison != 0 ? comparison : a.key.compareTo(b.key);
      });

    final highestCount = entries.first.value;

    // Preserve tied categories.
    final labels = entries
        .where((entry) => entry.value == highestCount)
        .map((entry) => _categoryLabel(entry.key))
        .join('، ');

    return MapEntry(labels, highestCount);
  }

  factory AreaStatisticsSection.fromHomeData(EmployeeHomeData data) {
    final statistics = data.areaStatistics.map((area) {
      final areaReports = data.reports.where(
        (report) => report.areaId?.trim() == area.areaId,
      );

      // Approved official categories only.
      final top = _topCategory(
        areaReports
            .map((report) => report.approvedStatisticsCategory)
            .whereType<String>(),
      );

      return AreaStatistic(
        areaId: area.areaId,
        areaName: area.areaName,

        // All reports are included in area totals.
        reportCount: area.totalCount,

        awaitingReviewCount: area.awaitingReviewCount,
        pendingCount: area.pendingCount,
        inProgressCount: area.inProgressCount,
        resolvedCount: area.resolvedCount,
        rejectedCount: area.rejectedCount,

        topCategory: top.key,
        topCategoryCount: top.value,
      );
    }).toList();

    // City-wide category statistics include approved
    // reports even when their area is not assigned.
    final overallTop = _topCategory(
      data.reports
          .map((report) => report.approvedStatisticsCategory)
          .whereType<String>(),
    );

    return AreaStatisticsSection(
      statistics: statistics,
      overallTopCategory: overallTop.key,
      overallTopCategoryCount: overallTop.value,
      unassignedAreaCount: data.unassignedAreaCount,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...statistics]
      ..sort((a, b) {
        final comparison = b.reportCount.compareTo(a.reportCount);

        return comparison != 0 ? comparison : a.areaId.compareTo(b.areaId);
      });

    final maxReports = sorted.isEmpty ? 0 : sorted.first.reportCount;

    final topAreas = sorted
        .where((area) => area.reportCount == maxReports)
        .map((area) => area.areaName)
        .join('، ');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'إحصائيات البلاغات حسب المنطقة',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          // Most frequent approved official category
          // across the employee's city.
          Card(
            child: ListTile(
              leading: const Icon(Icons.analytics_outlined, color: Colors.blue),
              title: const Text('التصنيف الرسمي الأكثر تكراراً في المدينة'),
              subtitle: Text(
                overallTopCategoryCount > 0
                    ? overallTopCategory
                    : 'لا توجد تصنيفات رسمية معتمدة حالياً',
              ),
              trailing: Text(
                '$overallTopCategoryCount',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),

          // Reports without an assigned area.
          if (unassignedAreaCount > 0)
            Card(
              color: Colors.orange.shade50,
              child: ListTile(
                leading: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange,
                ),
                title: const Text('بلاغات دون منطقة محددة'),
                subtitle: const Text(
                  'تدخل ضمن إجمالي المدينة، '
                  'ولا تدخل ضمن إحصائيات المناطق.',
                ),
                trailing: Text(
                  '$unassignedAreaCount',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

          const SizedBox(height: 8),

          // Empty area statistics.
          if (sorted.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(
                      Icons.bar_chart_outlined,
                      size: 38,
                      color: Colors.blueGrey,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'لا تتوفر إحصائيات للمناطق حالياً',
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 6),
                    Text(
                      'لا توجد بلاغات مرتبطة بمناطق محددة.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            // Area with the highest number of reports.
            Card(
              child: ListTile(
                leading: const Icon(Icons.location_on, color: Colors.redAccent),
                title: const Text('المنطقة الأكثر بلاغات'),
                subtitle: Text(topAreas),
                trailing: Text(
                  '$maxReports',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Statistics for each area.
            ...sorted.map((area) {
              final progress = maxReports == 0
                  ? 0.0
                  : area.reportCount / maxReports;

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              area.areaName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text('${area.reportCount} بلاغ'),
                        ],
                      ),

                      const SizedBox(height: 12),

                      LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(8),
                      ),

                      const SizedBox(height: 14),

                      // Review and operational counters.
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _statusChip(
                            'بانتظار المراجعة',
                            area.awaitingReviewCount,
                            Colors.deepPurple,
                          ),
                          _statusChip(
                            'قيد الانتظار',
                            area.pendingCount,
                            Colors.blue,
                          ),
                          _statusChip(
                            'قيد المعالجة',
                            area.inProgressCount,
                            Colors.orange.shade800,
                          ),
                          _statusChip(
                            'تم الحل',
                            area.resolvedCount,
                            Colors.green.shade800,
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      Text(
                        area.topCategoryCount > 0
                            ? 'التصنيف الرسمي الأكثر تكراراً: '
                                  '${area.topCategory} '
                                  '(${area.topCategoryCount})'
                            : 'لا توجد تصنيفات رسمية معتمدة',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $count',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
