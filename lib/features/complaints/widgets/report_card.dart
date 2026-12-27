import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

import '../../../models/report_categories.dart';

String reportLabel(String value) {
  final words = value.trim().replaceAll('_', ' ').split(RegExp(r'\s+'));
  return words
      .where((word) => word.isNotEmpty)
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

class ReportStatusBadge extends StatelessWidget {
  final String status;
  const ReportStatusBadge({super.key, required this.status});
  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (status.trim().toLowerCase()) {
      'resolved' => (Colors.green.shade800, Icons.check_circle_outline),
      'in_progress' ||
      'in progress' => (Colors.orange.shade900, Icons.schedule),
      'rejected' => (Colors.red.shade800, Icons.cancel_outlined),
      'awaiting_review' => (
        Colors.deepPurple.shade700,
        Icons.fact_check_outlined,
      ),
      _ => (Colors.blueGrey.shade800, Icons.hourglass_empty),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              localizedReportStatus(context, status),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ReportPriorityBadge extends StatelessWidget {
  final String priority;
  const ReportPriorityBadge({super.key, required this.priority});
  @override
  Widget build(BuildContext context) {
    final color = switch (priority.trim().toLowerCase()) {
      'high' || 'critical' => Colors.red.shade800,
      'medium' => Colors.orange.shade900,
      'low' => Colors.green.shade800,
      _ => Colors.blueGrey.shade800,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        localizedReportPriority(context, priority),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class ReportCard extends StatelessWidget {
  final String reportId;
  final String category;
  final String status;
  final String date;
  final String? imageUrl;
  final String? priority;
  final String? description;
  final VoidCallback? onTap;

  const ReportCard({
    super.key,
    required this.reportId,
    required this.category,
    required this.status,
    required this.date,
    this.imageUrl,
    this.priority,
    this.description,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final image = imageUrl?.trim();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 76,
                  height: 76,
                  child: image != null && image.isNotEmpty
                      ? Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stack) =>
                              _placeholder(context),
                        )
                      : _placeholder(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.categoryLabel(category),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      context.bi('بلاغ رقم $reportId', 'Report #$reportId'),
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (description != null &&
                        description!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ReportStatusBadge(status: status),
                        if (priority != null)
                          ReportPriorityBadge(priority: priority!),
                        Text(date, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 24, start: 4),
                  child: Icon(
                    context.isArabic ? Icons.chevron_left : Icons.chevron_right,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Icon(ReportCategories.icon(category), size: 30),
  );
}

String localizedReportStatus(BuildContext context, String status) {
  if (!context.isArabic) return reportLabel(status);

  final normalized = status.trim().toLowerCase().replaceAll(' ', '_');

  return switch (normalized) {
    'all' => 'الكل',
    'pending' => 'قيد الانتظار',
    'awaiting_review' => 'بانتظار المراجعة',
    'in_progress' => 'قيد الإصلاح',
    'resolved' => 'تم الحل',
    'rejected' => 'مرفوض',
    'approved' => 'معتمد',
    'new' => 'جديد',
    _ => reportLabel(status),
  };
}

String localizedReportPriority(BuildContext context, String priority) {
  if (!context.isArabic) {
    return '${reportLabel(priority)} priority';
  }

  return switch (priority.trim().toLowerCase()) {
    'high' => 'أولوية عالية',
    'medium' => 'أولوية متوسطة',
    'low' => 'أولوية منخفضة',
    'critical' => 'أولوية حرجة',
    _ => 'أولوية غير محددة',
  };
}
