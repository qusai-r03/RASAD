import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/features/complaints/widgets/correction_labels.dart';

ReportModel createReport({
  String category = 'pothole',
  String? aiPredictedCategory,
  String? citizenSelectedCategory,
  String? officialCategory,
  String? reviewStatus,
}) {
  return ReportModel(
    reportId: 'TEST-001',
    citizenId: 'test-citizen',
    cityId: 'amman',
    cityName: 'Amman',
    category: category,
    aiPredictedCategory: aiPredictedCategory,
    citizenSelectedCategory: citizenSelectedCategory,
    officialCategory: officialCategory,
    reviewStatus: reviewStatus,
    description: 'Test report',
    status: 'pending',
    priority: 'medium',
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime(2026, 12, 14),
  );
}

void main() {
  group('Correction category labels', () {
    test('Translates pothole correctly', () {
      expect(correctionCategoryLabel('pothole'), 'حفر الطرق');
    });

    test('Translates garbage correctly', () {
      expect(correctionCategoryLabel('garbage'), 'النفايات');
    });

    test('Translates street light correctly', () {
      expect(correctionCategoryLabel('street_light'), 'إنارة الشوارع');
    });

    test('Translates water leak correctly', () {
      expect(correctionCategoryLabel('water_leak'), 'تسرب المياه');
    });

    test('Handles uppercase category', () {
      expect(correctionCategoryLabel('POTHOLE'), 'حفر الطرق');
    });

    test('Handles surrounding whitespace', () {
      expect(correctionCategoryLabel('  garbage  '), 'النفايات');
    });

    test('Handles null category', () {
      expect(correctionCategoryLabel(null), 'تصنيف غير معروف');
    });

    test('Handles empty category', () {
      expect(correctionCategoryLabel(''), 'تصنيف غير معروف');
    });

    test('Handles unsupported category', () {
      expect(correctionCategoryLabel('unknown_category'), 'تصنيف غير معروف');
    });

    test('Handles whitespace-only category', () {
      expect(correctionCategoryLabel('   '), 'تصنيف غير معروف');
    });
  });

  group('Correction report category approval', () {
    test('Approved report displays official category', () {
      final report = createReport(
        category: 'pothole',
        citizenSelectedCategory: 'street_light',
        officialCategory: 'garbage',
        reviewStatus: 'approved',
      );

      expect(correctionReportCategory(report), 'النفايات');
    });

    test('Pending report displays unapproved citizen category', () {
      final report = createReport(
        citizenSelectedCategory: 'water_leak',
        officialCategory: 'garbage',
        reviewStatus: 'pending',
      );

      expect(correctionReportCategory(report), 'تسرب المياه (غير معتمد)');
    });

    test('Rejected report does not display official category', () {
      final report = createReport(
        citizenSelectedCategory: 'street_light',
        officialCategory: 'garbage',
        reviewStatus: 'rejected',
      );

      expect(correctionReportCategory(report), 'إنارة الشوارع (غير معتمد)');
    });

    test('Awaiting review displays unapproved category', () {
      final report = createReport(
        citizenSelectedCategory: 'garbage',
        reviewStatus: 'awaiting_review',
      );

      expect(correctionReportCategory(report), 'النفايات (غير معتمد)');
    });

    test('Legacy report displays original unapproved category', () {
      final report = createReport(category: 'pothole');

      expect(correctionReportCategory(report), 'حفر الطرق (غير معتمد)');
    });

    test('Approved report with missing official category', () {
      final report = createReport(
        citizenSelectedCategory: 'garbage',
        reviewStatus: 'approved',
      );

      expect(correctionReportCategory(report), 'النفايات (غير معتمد)');
    });

    test('Approved report with invalid official category', () {
      final report = createReport(
        citizenSelectedCategory: 'water_leak',
        officialCategory: 'invalid_category',
        reviewStatus: 'approved',
      );

      expect(correctionReportCategory(report), 'تسرب المياه (غير معتمد)');
    });

    test('Unknown original category remains unapproved', () {
      final report = createReport(category: 'unsupported_category');

      expect(correctionReportCategory(report), 'تصنيف غير معروف (غير معتمد)');
    });

    test('AI prediction is not treated as official category', () {
      final report = createReport(
        category: 'pothole',
        aiPredictedCategory: 'garbage',
        citizenSelectedCategory: 'street_light',
        reviewStatus: 'pending',
      );

      expect(correctionReportCategory(report), 'إنارة الشوارع (غير معتمد)');
    });

    test('Official category requires approved review status', () {
      final report = createReport(
        category: 'pothole',
        officialCategory: 'water_leak',
      );

      expect(correctionReportCategory(report), 'حفر الطرق (غير معتمد)');
    });
  });
}
