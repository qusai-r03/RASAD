import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/models/ai_prediction_model.dart';

void main() {
  final startedAt = DateTime.utc(2026, 12, 18, 12);

  Map<String, dynamic> validResponse() {
    return {
      'success': true,
      'aiPredictedCategory': 'pothole',
      'aiConfidence': 0.95,
      'severity': 'medium',
      'suggestedPriority': 'medium',
      'requiresManualSelection': false,
      'predictionId': 'test-prediction-reference',
      'predictionExpiresIn': 600,
    };
  }

  AiPredictionModel parse(Map<String, dynamic> data) {
    return AiPredictionModel.fromJson(data, requestStartedAt: startedAt);
  }

  group('Valid AI predictions', () {
    test('Parses a successful prediction', () {
      final model = parse(validResponse());

      expect(model.aiPredictedCategory, 'pothole');
      expect(model.aiConfidence, 0.95);
      expect(model.confidencePercentage, 95);
      expect(model.severity, 'medium');
      expect(model.suggestedPriority, 'medium');
      expect(model.requiresManualSelection, false);
      expect(model.predictionId, 'test-prediction-reference');
      expect(model.predictionExpiresIn, 600);
      expect(model.hasSuggestedPriority, true);
    });

    for (final category in AiPredictionModel.allowedCategories) {
      test('Supports category: $category', () {
        final model = parse({
          ...validResponse(),
          'aiPredictedCategory': category,
        });

        expect(model.aiPredictedCategory, category);
        expect(model.isUnknownCategory, false);
      });
    }

    test('Supports unknown category with manual selection', () {
      final model = parse({
        ...validResponse(),
        'aiPredictedCategory': null,
        'suggestedPriority': null,
        'requiresManualSelection': true,
      });

      expect(model.isUnknownCategory, true);
      expect(model.requiresManualSelection, true);
      expect(model.hasSuggestedPriority, false);
    });

    test('Supports low confidence prediction', () {
      final model = parse({
        ...validResponse(),
        'aiConfidence': 0.45,
        'suggestedPriority': null,
        'requiresManualSelection': true,
      });

      expect(model.isLowConfidence, true);
      expect(model.requiresManualSelection, true);
    });

    test('Supports confidence threshold of 70 percent', () {
      final model = parse({...validResponse(), 'aiConfidence': 0.70});

      expect(model.isLowConfidence, false);
      expect(model.requiresManualSelection, false);
    });

    test('Supports unknown severity without priority', () {
      final model = parse({
        ...validResponse(),
        'severity': 'unknown',
        'suggestedPriority': null,
      });

      expect(model.severity, 'unknown');
      expect(model.hasSuggestedPriority, false);
    });

    test('Supports zero confidence with manual selection', () {
      final model = parse({
        ...validResponse(),
        'aiConfidence': 0,
        'suggestedPriority': null,
        'requiresManualSelection': true,
      });

      expect(model.aiConfidence, 0);
      expect(model.isLowConfidence, true);
    });

    test('Supports full confidence', () {
      final model = parse({...validResponse(), 'aiConfidence': 1});

      expect(model.confidencePercentage, 100);
    });
  });

  group('Invalid AI responses', () {
    final invalidFields = <String, Object?>{
      'success': false,
      'aiPredictedCategory': 'invalid_category',
      'aiConfidence': '95%',
      'severity': 'critical',
      'suggestedPriority': 'urgent',
      'requiresManualSelection': 'false',
      'predictionId': '',
      'predictionExpiresIn': 0,
    };

    for (final entry in invalidFields.entries) {
      test('Rejects invalid ${entry.key}', () {
        expect(
          () => parse({...validResponse(), entry.key: entry.value}),
          throwsFormatException,
        );
      });
    }

    for (final confidence in [-0.1, 1.1, double.nan, double.infinity]) {
      test('Rejects invalid confidence: $confidence', () {
        expect(
          () => parse({...validResponse(), 'aiConfidence': confidence}),
          throwsFormatException,
        );
      });
    }

    test('Rejects missing prediction ID', () {
      final data = validResponse()..remove('predictionId');

      expect(() => parse(data), throwsFormatException);
    });

    test('Rejects missing confidence', () {
      final data = validResponse()..remove('aiConfidence');

      expect(() => parse(data), throwsFormatException);
    });

    test('Rejects prediction ID with surrounding whitespace', () {
      expect(
        () =>
            parse({...validResponse(), 'predictionId': ' invalid-reference '}),
        throwsFormatException,
      );
    });

    test('Rejects expiration exceeding 600 seconds', () {
      expect(
        () => parse({...validResponse(), 'predictionExpiresIn': 601}),
        throwsFormatException,
      );
    });

    test('Rejects unknown category without manual selection', () {
      expect(
        () => parse({
          ...validResponse(),
          'aiPredictedCategory': null,
          'suggestedPriority': null,
          'requiresManualSelection': false,
        }),
        throwsFormatException,
      );
    });

    test('Rejects low confidence without manual selection', () {
      expect(
        () => parse({
          ...validResponse(),
          'aiConfidence': 0.30,
          'suggestedPriority': null,
          'requiresManualSelection': false,
        }),
        throwsFormatException,
      );
    });

    test('Rejects suggested priority with manual selection', () {
      expect(
        () => parse({
          ...validResponse(),
          'aiConfidence': 0.30,
          'requiresManualSelection': true,
        }),
        throwsFormatException,
      );
    });

    test('Rejects priority inconsistent with severity', () {
      expect(
        () => parse({...validResponse(), 'suggestedPriority': 'high'}),
        throwsFormatException,
      );
    });

    test('Rejects priority for unknown severity', () {
      expect(
        () => parse({...validResponse(), 'severity': 'unknown'}),
        throwsFormatException,
      );
    });
  });

  group('Prediction expiry', () {
    test('Calculates expiration from request start', () {
      final model = parse(validResponse());

      expect(model.expiresAt, startedAt.add(const Duration(minutes: 10)));
    });

    test('Prediction is valid before expiration', () {
      final model = parse(validResponse());

      expect(
        model.isExpiredAt(startedAt.add(const Duration(seconds: 599))),
        false,
      );
    });

    test('Prediction expires at the exact deadline', () {
      final model = parse(validResponse());

      expect(
        model.isExpiredAt(startedAt.add(const Duration(seconds: 600))),
        true,
      );
    });

    test('Prediction remains expired after deadline', () {
      final model = parse(validResponse());

      expect(
        model.isExpiredAt(startedAt.add(const Duration(seconds: 601))),
        true,
      );
    });
  });

  group('Arabic labels', () {
    test('Returns Arabic category labels', () {
      expect(AiPredictionModel.categoryLabel('pothole'), 'حفر الطرق');

      expect(AiPredictionModel.categoryLabel('garbage'), 'النفايات');

      expect(
        AiPredictionModel.categoryLabel('damaged_sidewalk'),
        'الأرصفة المتضررة',
      );

      expect(AiPredictionModel.categoryLabel('stray_dogs'), 'الكلاب الضالة');
    });

    test('Handles unknown category label', () {
      expect(AiPredictionModel.categoryLabel(null), 'تصنيف غير معروف');

      expect(AiPredictionModel.categoryLabel('invalid'), 'تصنيف غير معروف');
    });

    test('Returns Arabic priority labels', () {
      expect(AiPredictionModel.priorityLabel('low'), 'منخفضة');
      expect(AiPredictionModel.priorityLabel('medium'), 'متوسطة');
      expect(AiPredictionModel.priorityLabel('high'), 'مرتفعة');
      expect(AiPredictionModel.priorityLabel(null), 'غير محددة');
    });
  });
}
