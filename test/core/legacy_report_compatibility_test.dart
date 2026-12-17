import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/models/report_model.dart';

ReportModel makeReport({
  String status = 'pending',
  String? review,
  String? official,
  String? selected,
  String? reviewedBy,
  DateTime? reviewedAt,
}) {
  return ReportModel(
    reportId: 'TEST-001',
    citizenId: 'citizen-test',
    cityId: 'amman',
    category: 'pothole',
    description: 'Compatibility test',
    priority: 'medium',
    status: status,
    reviewStatus: review,
    officialCategory: official,
    citizenSelectedCategory: selected,
    reviewedBy: reviewedBy,
    reviewedAt: reviewedAt,
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('Week 5 legacy complaint compatibility', () {
    test('Resolved legacy complaint stays resolved', () {
      final r = makeReport(status: 'resolved');
      expect(r.effectiveDisplayStatus, 'resolved');
    });

    test('Legacy work in progress remains in progress', () {
      final r = makeReport(status: 'in_progress');
      expect(r.effectiveDisplayStatus, 'in_progress');
    });

    test('Pending legacy complaint awaits review', () {
      expect(makeReport().effectiveDisplayStatus, 'awaiting_review');
    });

    test('Legacy resolved report cannot enter review', () {
      expect(makeReport(status: 'resolved').isAwaitingReview, isFalse);
    });

    test('Legacy in progress report cannot enter review', () {
      expect(makeReport(status: 'in_progress').isAwaitingReview, isFalse);
    });

    test('Legacy approval is never fabricated', () {
      final r = makeReport(status: 'resolved');
      expect(r.reviewStatus, isNull);
    });

    test('Resolution date is never fabricated', () {
      final r = makeReport(status: 'resolved');
      expect(r.resolvedAt, isNull);
    });

    test('Legacy category remains visible', () {
      expect(makeReport().displayCategory, 'pothole');
    });

    test('Citizen selection remains independent', () {
      final r = makeReport(selected: 'garbage');
      expect(r.displayCategory, 'garbage');
      expect(r.category, 'pothole');
    });

    test('Official category takes display precedence', () {
      final r = makeReport(official: 'water_leak', selected: 'garbage');
      expect(r.displayCategory, 'water_leak');
    });

    test('Legacy report excluded from approved statistics', () {
      final r = makeReport(status: 'resolved');
      expect(r.approvedStatisticsCategory, isNull);
    });

    test('Approved resolved report remains resolved', () {
      final r = makeReport(status: 'resolved', review: 'approved');
      expect(r.effectiveDisplayStatus, 'resolved');
    });

    test('Approved pending report remains pending', () {
      final r = makeReport(review: 'approved');
      expect(r.effectiveDisplayStatus, 'pending');
    });

    test('Rejected report remains rejected', () {
      final r = makeReport(review: 'rejected');
      expect(r.effectiveDisplayStatus, 'rejected');
    });

    test('Explicit awaiting review remains available', () {
      final r = makeReport(review: 'awaiting_review');
      expect(r.isAwaitingReview, isTrue);
    });

    test('Unknown review state cannot grant approval', () {
      final r = makeReport(review: 'unexpected');
      expect(r.effectiveDisplayStatus, 'unknown');
      expect(r.isAwaitingReview, isFalse);
    });

    test('Existing reviewer prevents duplicate review', () {
      final r = makeReport(reviewedBy: 'employee-test');
      expect(r.isAwaitingReview, isFalse);
    });

    test('Existing review timestamp prevents duplicate review', () {
      final r = makeReport(reviewedAt: DateTime.utc(2026));
      expect(r.isAwaitingReview, isFalse);
    });

    test('AI category remains unavailable without inference', () {
      expect(makeReport().aiPredictedCategory, isNull);
    });

    test('Original GPS remains unchanged', () {
      final r = makeReport(status: 'resolved');
      expect(r.latitude, 31.95);
      expect(r.longitude, 35.91);
      expect(r.officialLatitude, isNull);
      expect(r.officialLongitude, isNull);
    });
  });
}
