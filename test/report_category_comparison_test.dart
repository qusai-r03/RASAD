import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/features/complaints/widgets/report_category_comparison.dart';

void main() {
  Future<void> renderComparison(
    WidgetTester tester, {
    String? aiPrediction,
    double? aiConfidence,
    String? citizenSelection,
    String? officialCategory,
    String? legacyCategory,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReportCategoryComparison(
            aiPrediction: aiPrediction,
            aiConfidence: aiConfidence,
            citizenSelection: citizenSelection,
            officialCategory: officialCategory,
            legacyCategory: legacyCategory,
          ),
        ),
      ),
    );
  }

  testWidgets('Displays all three category labels', (tester) async {
    await renderComparison(tester);

    expect(find.text('AI Prediction'), findsOneWidget);
    expect(find.text('Citizen Selection'), findsOneWidget);
    expect(find.text('Official Category'), findsOneWidget);
  });

  testWidgets('Displays three different category values', (tester) async {
    await renderComparison(
      tester,
      aiPrediction: 'garbage',
      citizenSelection: 'pothole',
      officialCategory: 'water_leak',
    );

    expect(find.text('Garbage'), findsOneWidget);
    expect(find.text('Road potholes'), findsOneWidget);
    expect(find.text('Water leakage'), findsOneWidget);
    expect(find.text('Not available'), findsNothing);
  });

  testWidgets('Handles legacy reports with missing categories', (tester) async {
    await renderComparison(tester);

    expect(find.text('Not available'), findsNWidgets(3));
  });

  testWidgets('Handles partially available categories', (tester) async {
    await renderComparison(tester, citizenSelection: 'pothole');

    expect(find.text('Road potholes'), findsOneWidget);
    expect(find.text('Not available'), findsNWidgets(2));
  });

  testWidgets('Handles empty and whitespace category values', (tester) async {
    await renderComparison(
      tester,
      aiPrediction: '',
      citizenSelection: '   ',
      officialCategory: null,
    );

    expect(find.text('Not available'), findsNWidgets(3));
  });

  testWidgets('Legacy value is not attributed to AI or citizen', (
    tester,
  ) async {
    await renderComparison(tester, legacyCategory: 'pothole');
    expect(find.text('Stored category (unverified source)'), findsOneWidget);
    expect(find.text('Road potholes'), findsOneWidget);
    expect(find.text('Not available'), findsNWidgets(3));
  });

  testWidgets('Explicit citizen selection takes precedence', (tester) async {
    await renderComparison(
      tester,
      legacyCategory: 'pothole',
      citizenSelection: 'garbage',
    );
    expect(find.text('Stored category (unverified source)'), findsNothing);
    expect(find.text('Road potholes'), findsNothing);
    expect(find.text('Garbage'), findsOneWidget);
  });

  testWidgets('Handles identical category values', (tester) async {
    await renderComparison(
      tester,
      aiPrediction: 'pothole',
      citizenSelection: 'pothole',
      officialCategory: 'pothole',
    );

    expect(find.text('Road potholes'), findsNWidgets(3));
    expect(find.text('Not available'), findsNothing);
  });

  testWidgets('Displays valid AI confidence', (tester) async {
    await renderComparison(tester, aiPrediction: 'pothole', aiConfidence: 0.95);

    expect(find.text('AI confidence: 95%'), findsOneWidget);
  });

  testWidgets('Does not invent confidence for legacy reports', (tester) async {
    await renderComparison(tester, legacyCategory: 'pothole');

    expect(find.textContaining('AI confidence:'), findsNothing);
  });

  testWidgets('Hides confidence without a valid AI category', (tester) async {
    for (final category in [null, '', 'unknown']) {
      await renderComparison(
        tester,
        aiPrediction: category,
        aiConfidence: 0.95,
      );

      expect(find.textContaining('AI confidence:'), findsNothing);
    }
  });

  testWidgets('Rejects invalid confidence values', (tester) async {
    for (final confidence in [null, -0.1, 1.1, double.nan, double.infinity]) {
      await renderComparison(
        tester,
        aiPrediction: 'pothole',
        aiConfidence: confidence,
      );

      expect(find.textContaining('AI confidence:'), findsNothing);
    }
  });

  testWidgets('Handles zero and maximum confidence', (tester) async {
    await renderComparison(tester, aiPrediction: 'pothole', aiConfidence: 0.0);

    expect(find.text('AI confidence: 0%'), findsOneWidget);

    await renderComparison(tester, aiPrediction: 'pothole', aiConfidence: 1.0);

    expect(find.text('AI confidence: 100%'), findsOneWidget);
  });
}
