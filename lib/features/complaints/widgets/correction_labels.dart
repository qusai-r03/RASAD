import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';
import '../../../models/report_categories.dart';
import '../../../models/report_model.dart';

String correctionCategoryLabel(String? category) =>
    ReportCategories.label(category);

String correctionReportCategory(ReportModel report) {
  final official = report.officialCategory;

  if (report.reviewStatus == 'approved' &&
      ReportCategories.readable.contains(official)) {
    return correctionCategoryLabel(official);
  }

  final proposed = report.citizenSelectedCategory ?? report.category;

  return '${correctionCategoryLabel(proposed)} (غير معتمد)';
}

String localizedCorrectionReportCategory(
  BuildContext context,
  ReportModel report,
) {
  final official = report.officialCategory;

  if (report.reviewStatus == 'approved' &&
      ReportCategories.readable.contains(official)) {
    return context.categoryLabel(official ?? '');
  }

  final proposed = report.citizenSelectedCategory ?? report.category;
  final label = context.categoryLabel(proposed);

  return context.bi('$label (غير معتمد)', '$label (Unapproved)');
}

String localizedCorrectionLabel(
  BuildContext context,
  String value,
  String arabicFallback,
) {
  if (context.isArabic) return arabicFallback;

  const english = {
    'incorrect_category': 'Incorrect category',
    'incorrect_status': 'Incorrect report status',
    'incorrect_location': 'Incorrect location',
    'other': 'Other reason',
    'pending': 'Pending',
    'accepted': 'Accepted',
    'rejected': 'Rejected',
    'in_progress': 'In progress',
    'resolved': 'Resolved',
    'approved': 'Approved',
    'awaiting_review': 'Awaiting review',
  };

  return english[value] ?? 'Unknown';
}
