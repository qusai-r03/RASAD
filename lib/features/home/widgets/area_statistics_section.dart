import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

import '../../../models/report_categories.dart';
import '../../../core/services/city_employee_home_service.dart';

class AreaStatistic {
  final String areaId;
  final String areaName;

  final int reportCount;
  final int approvedCount;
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
    required this.approvedCount,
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
        .map((entry) => ReportCategories.label(entry.key))
        .join('، ');

    return MapEntry(labels, highestCount);
  }

  factory AreaStatisticsSection.fromHomeData(EmployeeHomeData data) {
    final byArea = <String, List<String>>{};
    for (final report in data.reports) {
      final id = report.effectiveAreaId;
      final category = report.approvedStatisticsCategory;
      if (id != null && category != null) {
        (byArea[id] ??= <String>[]).add(category);
      }
    }
    final statistics = data.areaStatistics.map((area) {
      final top = _topCategory(byArea[area.areaId] ?? const <String>[]);

      return AreaStatistic(
        areaId: area.areaId,
        areaName: area.areaName,

        // All reports are included in area totals.
        reportCount: area.totalCount,
        approvedCount: area.approvedCount,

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
        final comparison = b.approvedCount.compareTo(a.approvedCount);

        return comparison != 0 ? comparison : a.areaId.compareTo(b.areaId);
      });

    final maxReports = sorted.isEmpty ? 0 : sorted.first.approvedCount;

    final topAreas = sorted
        .where((area) => area.approvedCount == maxReports)
        .map((area) => area.areaName)
        .join('، ');

    return Directionality(
      textDirection: Directionality.of(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.bi('إحصائيات البلاغات حسب المنطقة', 'Reports by area'),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          // Most frequent approved official category
          // across the employee's city.
          Card(
            child: ListTile(
              leading: const Icon(Icons.analytics_outlined, color: Colors.blue),
              title: Text(
                context.bi(
                  'التصنيف الرسمي الأكثر تكراراً في المدينة',
                  'Most frequent official category in the city',
                ),
              ),
              subtitle: Text(
                overallTopCategoryCount > 0
                    ? _localizedCategoryList(context, overallTopCategory)
                    : context.bi(
                        'لا توجد تصنيفات رسمية معتمدة حالياً',
                        'No approved official categories yet',
                      ),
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
                title: Text(
                  context.bi(
                    'بلاغات دون منطقة محددة',
                    'Reports without an assigned area',
                  ),
                ),
                subtitle: Text(
                  context.bi(
                    'تدخل ضمن إجمالي المدينة، ولا تدخل ضمن إحصائيات المناطق.',
                    'Included in city totals, but excluded from area statistics.',
                  ),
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.bar_chart_outlined,
                      size: 38,
                      color: Colors.blueGrey,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      context.bi(
                        'لا تتوفر إحصائيات للمناطق حالياً',
                        'Area statistics are currently unavailable',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.bi(
                        'لا توجد بلاغات مرتبطة بمناطق محددة.',
                        'No reports are linked to specific areas.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey),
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
                title: Text(
                  context.bi(
                    'المنطقة الأكثر بلاغات مقبولة',
                    'Area with the most approved reports',
                  ),
                ),
                subtitle: Text(
                  maxReports == 0
                      ? context.bi(
                          'لا توجد بلاغات مقبولة بمناطق محددة',
                          'No approved reports in assigned areas',
                        )
                      : topAreas,
                ),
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
                  : area.approvedCount / maxReports;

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
                          Text(
                            context.bi(
                              'المقبولة: ${area.approvedCount} من ${area.reportCount}',
                              'Approved: ${area.approvedCount} of ${area.reportCount}',
                            ),
                          ),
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
                            context.bi('بانتظار المراجعة', 'Awaiting review'),
                            area.awaitingReviewCount,
                            Colors.deepPurple,
                          ),
                          _statusChip(
                            context.bi('قيد الانتظار', 'Pending'),
                            area.pendingCount,
                            Colors.blue,
                          ),
                          _statusChip(
                            context.bi('قيد الإصلاح', 'In progress'),
                            area.inProgressCount,
                            Colors.orange.shade800,
                          ),
                          _statusChip(
                            context.bi('تم الحل', 'Resolved'),
                            area.resolvedCount,
                            Colors.green.shade800,
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      Text(
                        area.topCategoryCount > 0
                            ? context.bi(
                                'التصنيف الرسمي الأكثر تكراراً: ${_localizedCategoryList(context, area.topCategory)} (${area.topCategoryCount})',
                                'Most frequent official category: ${_localizedCategoryList(context, area.topCategory)} (${area.topCategoryCount})',
                              )
                            : context.bi(
                                'لا توجد تصنيفات رسمية معتمدة',
                                'No approved official categories',
                              ),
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

  String _localizedCategoryList(BuildContext context, String labels) {
    if (context.isArabic) return labels;

    return labels
        .split('،')
        .map((value) {
          final name = value.trim();

          for (final key in ReportCategories.readable) {
            if (ReportCategories.label(key) == name) {
              return context.categoryLabel(key);
            }
          }

          return name;
        })
        .join(', ');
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
