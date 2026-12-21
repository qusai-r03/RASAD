import 'package:city_issue_reporter/models/report_model.dart';
import 'package:flutter_test/flutter_test.dart';

ReportModel report({String? review, String? official, String status = 'pending'}) =>
    ReportModel(
      reportId: 'TEST-001',
      citizenId: 'citizenA',
      cityId: 'amman',
      category: 'pothole',
      aiPredictedCategory: 'garbage',
      citizenSelectedCategory: 'water_leak',
      officialCategory: official,
      reviewStatus: review,
      description: 'Test',
      status: status,
      priority: 'medium',
      latitude: 31.95,
      longitude: 35.91,
      createdAt: DateTime(2026, 11, 27),
    );

void main() {
  test('all approved official categories are eligible', () {
    for (final category in ['pothole', 'garbage', 'street_light', 'water_leak', 'stray_dogs', 'damaged_sidewalk']) {
      expect(report(review: 'approved', official: category).approvedStatisticsCategory, category);
    }
  });
  test('pending review does not count as official classification', () {
    for (final review in [null, 'pending', 'awaiting_review']) {
      expect(report(review: review, official: 'pothole').approvedStatisticsCategory, isNull);
    }
  });
  test('rejected reports are excluded from approved category statistics', () {
    expect(report(review: 'rejected', official: 'pothole').approvedStatisticsCategory, isNull);
  });
  test('unknown review status is not treated as approval', () {
    expect(report(review: 'unknown', official: 'pothole').approvedStatisticsCategory, isNull);
  });
  test('missing or invalid official category never falls back to citizen or AI category', () {
    for (final category in [null, '', '   ', 'unknown']) {
      expect(report(review: 'approved', official: category).approvedStatisticsCategory, isNull);
    }
  });
  test('resolution status does not affect approved category eligibility', () {
    for (final status in ['pending', 'in_progress', 'resolved']) {
      expect(report(review: 'approved', official: 'garbage', status: status).approvedStatisticsCategory, 'garbage');
    }
  });
  test('statistics policy does not mutate original category data', () {
    final value = report(review: 'approved', official: 'street_light');
    expect(value.approvedStatisticsCategory, 'street_light');
    expect(value.category, 'pothole');
    expect(value.aiPredictedCategory, 'garbage');
    expect(value.citizenSelectedCategory, 'water_leak');
  });
}
