import 'package:flutter/material.dart';

class AreaStatistic {
  final String areaName;
  final int reportCount;
  final String topCategory;
  final int topCategoryCount;

  const AreaStatistic({
    required this.areaName,
    required this.reportCount,
    required this.topCategory,
    required this.topCategoryCount,
  });
}

class AreaStatisticsSection extends StatelessWidget {
  final List<AreaStatistic> statistics;

  const AreaStatisticsSection({super.key, required this.statistics});

  @override
  Widget build(BuildContext context) {
    final sorted = [...statistics]
      ..sort((a, b) => b.reportCount.compareTo(a.reportCount));

    final maxReports = sorted.isEmpty ? 0 : sorted.first.reportCount;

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
          if (sorted.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(
                      Icons.bar_chart_outlined,
                      size: 38,
                      color: Colors.blueGrey,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'لا تتوفر إحصائيات للمناطق حاليًا',
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 6),
                    Text(
                      'ستظهر الإحصائيات بعد ربط البلاغات بالمناطق.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.location_on),
                title: const Text('المنطقة الأكثر بلاغات'),
                subtitle: Text(sorted.first.areaName),
                trailing: Text(
                  '${sorted.first.reportCount}',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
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
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text('${area.reportCount} بلاغ'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'التصنيف الأكثر تكرارًا: '
                        '${area.topCategory} '
                        '(${area.topCategoryCount})',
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
}
