import '../../../models/report_categories.dart';
import '../../../models/report_model.dart';

String correctionCategoryLabel(String? category) => ReportCategories.label(category);

String correctionReportCategory(ReportModel report) {
  final official = report.officialCategory;

  if (report.reviewStatus == 'approved' &&
      ReportCategories.readable.contains(official)) {
    return correctionCategoryLabel(official);
  }

  final proposed = report.citizenSelectedCategory ?? report.category;

  return '${correctionCategoryLabel(proposed)} (غير معتمد)';
}
