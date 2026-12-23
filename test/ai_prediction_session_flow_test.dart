import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:city_issue_reporter/core/services/ai_prediction_service.dart';
import 'package:city_issue_reporter/features/complaints/screens/add_report_screen.dart';
import 'package:city_issue_reporter/features/complaints/screens/category_confirmation_screen.dart';
import 'package:city_issue_reporter/models/ai_prediction_model.dart';

void main() {
  final firstBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  final replacementBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1Pe'
    'AAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
  );

  XFile createPhoto(Uint8List bytes, {String name = 'report.png'}) {
    return XFile.fromData(
      Uint8List.fromList(bytes),
      name: name,
      mimeType: 'image/png',
    );
  }

  AiPredictionModel createPrediction({
    String id = 'prediction-1',
    String category = 'pothole',
  }) {
    return AiPredictionModel.fromJson({
      'success': true,
      'aiPredictedCategory': category,
      'aiConfidence': 0.95,
      'severity': 'high',
      'suggestedPriority': 'high',
      'requiresManualSelection': false,
      'predictionId': id,
      'predictionExpiresIn': 600,
    }, requestStartedAt: DateTime.now());
  }

  Future<void> mountScreen(
    WidgetTester tester, {
    required ReportPhotoPicker photoPicker,
    required AiImagePredictor predictor,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));

    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: AddReportScreen.preview(
          photoPicker: photoPicker,
          predictor: predictor,
          onPreviewConfirmed: (_) {},
        ),
      ),
    );

    await tester.pumpAndSettle();
  }

  Future<void> takePhoto(WidgetTester tester) async {
    final button = find.byKey(const Key('report-camera-button'));

    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> openCategory(WidgetTester tester, {bool settle = true}) async {
    final button = find.byKey(const Key('report-next-button'));

    await tester.ensureVisible(button);
    await tester.tap(button);

    await tester.pump();

    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 400));

      await tester.pump();
    }

    expect(find.byType(CategoryConfirmationScreen), findsOneWidget);
  }

  Future<void> returnToCamera(WidgetTester tester) async {
    final context = tester.element(find.byType(CategoryConfirmationScreen));

    Navigator.of(context).pop();

    await tester.pumpAndSettle();

    expect(find.byType(AddReportScreen), findsOneWidget);
  }

  CategoryConfirmationScreen categoryScreen(WidgetTester tester) {
    return tester.widget<CategoryConfirmationScreen>(
      find.byType(CategoryConfirmationScreen),
    );
  }

  group('Prediction session camera integration', () {
    testWidgets('Returning with the same photo reuses prediction', (
      tester,
    ) async {
      int calls = 0;

      final photo = createPhoto(firstBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async => photo,
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          return createPrediction(id: 'prediction-$calls');
        },
      );

      await takePhoto(tester);
      await openCategory(tester);

      final firstSession = categoryScreen(tester).predictionSession!;

      expect(calls, 1);
      expect(firstSession.predictionId, 'prediction-1');

      await returnToCamera(tester);
      await openCategory(tester);

      final secondSession = categoryScreen(tester).predictionSession!;

      expect(calls, 1);
      expect(secondSession, same(firstSession));
      expect(secondSession.predictionId, 'prediction-1');

      expect(find.byKey(const Key('ai-predicted-category')), findsOneWidget);
    });

    testWidgets('Cancelling camera preserves prediction session', (
      tester,
    ) async {
      int calls = 0;
      int pickerCalls = 0;

      final photo = createPhoto(firstBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async {
          pickerCalls++;

          return pickerCalls == 1 ? photo : null;
        },
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          return createPrediction();
        },
      );

      await takePhoto(tester);
      await openCategory(tester);

      final firstSession = categoryScreen(tester).predictionSession!;

      await returnToCamera(tester);

      // Cancel the second camera selection.
      await takePhoto(tester);
      await openCategory(tester);

      expect(pickerCalls, 2);
      expect(calls, 1);

      expect(categoryScreen(tester).predictionSession, same(firstSession));

      expect(firstSession.isInvalidated, isFalse);
    });

    testWidgets('Invalid replacement preserves previous session', (
      tester,
    ) async {
      int calls = 0;
      int pickerCalls = 0;

      final photo = createPhoto(firstBytes);

      final invalidPhoto = createPhoto(Uint8List(0));

      await mountScreen(
        tester,
        photoPicker: (_) async {
          pickerCalls++;

          return pickerCalls == 1 ? photo : invalidPhoto;
        },
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          return createPrediction();
        },
      );

      await takePhoto(tester);
      await openCategory(tester);

      final firstSession = categoryScreen(tester).predictionSession!;

      await returnToCamera(tester);

      // Invalid photo must not replace the valid one.
      await takePhoto(tester);
      await openCategory(tester);

      expect(calls, 1);

      expect(categoryScreen(tester).predictionSession, same(firstSession));

      expect(firstSession.isInvalidated, isFalse);
    });

    testWidgets('Replacement image invalidates previous prediction', (
      tester,
    ) async {
      int calls = 0;
      int pickerCalls = 0;

      final firstPhoto = createPhoto(firstBytes, name: 'first.png');

      final secondPhoto = createPhoto(
        replacementBytes,
        name: 'replacement.png',
      );

      await mountScreen(
        tester,
        photoPicker: (_) async {
          pickerCalls++;

          return pickerCalls == 1 ? firstPhoto : secondPhoto;
        },
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          if (calls == 1) {
            expect(imageBytes, orderedEquals(firstBytes));

            return createPrediction(id: 'first-prediction');
          }

          expect(imageBytes, orderedEquals(replacementBytes));

          return createPrediction(
            id: 'replacement-prediction',
            category: 'garbage',
          );
        },
      );

      await takePhoto(tester);
      await openCategory(tester);

      final oldSession = categoryScreen(tester).predictionSession!;

      await returnToCamera(tester);
      await takePhoto(tester);

      expect(oldSession.isInvalidated, isTrue);
      expect(oldSession.predictionId, isNull);

      await openCategory(tester);

      final newSession = categoryScreen(tester).predictionSession!;

      expect(calls, 2);
      expect(newSession, isNot(same(oldSession)));

      expect(newSession.predictionId, 'replacement-prediction');

      expect(newSession.currentPrediction?.aiPredictedCategory, 'garbage');
    });

    testWidgets('Navigating back during analysis reuses pending request', (
      tester,
    ) async {
      int calls = 0;

      final completer = Completer<AiPredictionModel>();
      final photo = createPhoto(firstBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async => photo,
        predictor: ({required imageBytes, required mimeType}) {
          calls++;

          return completer.future;
        },
      );

      await takePhoto(tester);

      await openCategory(tester, settle: false);

      expect(find.byKey(const Key('ai-loading')), findsOneWidget);

      final firstSession = categoryScreen(tester).predictionSession!;

      expect(calls, 1);

      await returnToCamera(tester);

      await openCategory(tester, settle: false);

      expect(calls, 1);

      expect(categoryScreen(tester).predictionSession, same(firstSession));

      completer.complete(createPrediction(id: 'pending-prediction'));

      await tester.pumpAndSettle();

      expect(calls, 1);

      expect(firstSession.predictionId, 'pending-prediction');

      expect(find.byKey(const Key('ai-loading')), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('Late old response cannot replace new prediction', (
      tester,
    ) async {
      int calls = 0;
      int pickerCalls = 0;

      final oldResponse = Completer<AiPredictionModel>();

      final firstPhoto = createPhoto(firstBytes);

      final secondPhoto = createPhoto(replacementBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async {
          pickerCalls++;

          return pickerCalls == 1 ? firstPhoto : secondPhoto;
        },
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          if (calls == 1) {
            return oldResponse.future;
          }

          return createPrediction(
            id: 'new-image-prediction',
            category: 'garbage',
          );
        },
      );

      await takePhoto(tester);

      await openCategory(tester, settle: false);

      final oldSession = categoryScreen(tester).predictionSession!;

      await returnToCamera(tester);

      await takePhoto(tester);
      await openCategory(tester);

      final newSession = categoryScreen(tester).predictionSession!;

      expect(calls, 2);
      expect(oldSession.isInvalidated, isTrue);

      oldResponse.complete(createPrediction(id: 'old-image-prediction'));

      await tester.pumpAndSettle();

      expect(oldSession.predictionId, isNull);

      expect(newSession.predictionId, 'new-image-prediction');

      expect(newSession.currentPrediction?.aiPredictedCategory, 'garbage');

      expect(tester.takeException(), isNull);
    });

    testWidgets('Failed prediction requires explicit retry after navigation', (
      tester,
    ) async {
      int calls = 0;

      final photo = createPhoto(firstBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async => photo,
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          if (calls == 1) {
            throw const AiPredictionException('Network failure');
          }

          return createPrediction(id: 'retry-prediction');
        },
      );

      await takePhoto(tester);
      await openCategory(tester);

      expect(calls, 1);

      expect(find.byKey(const Key('ai-error')), findsOneWidget);

      await returnToCamera(tester);
      await openCategory(tester);

      // Navigation must not repeat the failed request.
      expect(calls, 1);

      final retryButton = find.byKey(const Key('ai-retry'));

      await tester.ensureVisible(retryButton);
      await tester.tap(retryButton);

      await tester.pumpAndSettle();

      expect(calls, 2);

      expect(
        categoryScreen(tester).predictionSession!.predictionId,
        'retry-prediction',
      );

      expect(find.byKey(const Key('ai-error')), findsNothing);
    });

    testWidgets('Rate limit remains active across navigation', (tester) async {
      int calls = 0;

      final photo = createPhoto(firstBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async => photo,
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          throw const AiPredictionException(
            'Rate limited',
            statusCode: 429,
            retryAfterSeconds: 600,
          );
        },
      );

      await takePhoto(tester);
      await openCategory(tester);

      expect(calls, 1);

      final firstSession = categoryScreen(tester).predictionSession!;

      await returnToCamera(tester);
      await openCategory(tester);

      expect(calls, 1);

      expect(categoryScreen(tester).predictionSession, same(firstSession));

      final retryButton = tester.widget<OutlinedButton>(
        find.byKey(const Key('ai-retry')),
      );

      expect(retryButton.onPressed, isNull);
      expect(firstSession.canRetry, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pump();
    });

    testWidgets('Closing reporting flow invalidates prediction session', (
      tester,
    ) async {
      final completer = Completer<AiPredictionModel>();

      final photo = createPhoto(firstBytes);

      await mountScreen(
        tester,
        photoPicker: (_) async => photo,
        predictor: ({required imageBytes, required mimeType}) {
          return completer.future;
        },
      );

      await takePhoto(tester);

      await openCategory(tester, settle: false);

      final session = categoryScreen(tester).predictionSession!;

      expect(session.isAnalyzing, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pump();

      expect(session.isInvalidated, isTrue);

      completer.complete(createPrediction());

      await tester.pumpAndSettle();

      expect(session.predictionId, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
