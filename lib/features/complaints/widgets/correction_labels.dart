import '../../../models/report_model.dart';

const _categoryLabels = <String, String>{
  'pothole': 'حفر الطرق',
  'garbage': 'النفايات',
  'street_light': 'إنارة الشوارع',
  'water_leak': 'تسرب المياه',
};

String correctionCategoryLabel(String? category) {
  final value = category?.trim().toLowerCase();

  return _categoryLabels[value] ?? 'تصنيف غير معروف';
}

String correctionReportCategory(ReportModel report) {
  final official = report.officialCategory;

  if (report.reviewStatus == 'approved' &&
      _categoryLabels.containsKey(official)) {
    return correctionCategoryLabel(official);
  }

  final proposed = report.citizenSelectedCategory ?? report.category;

  return '${correctionCategoryLabel(proposed)} (غير معتمد)';
}
