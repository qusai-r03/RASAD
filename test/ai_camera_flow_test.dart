import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:city_issue_reporter/models/ai_prediction_model.dart';
import 'package:city_issue_reporter/core/services/ai_prediction_service.dart';
import 'package:city_issue_reporter/features/complaints/screens/add_report_screen.dart';
import 'package:city_issue_reporter/features/complaints/screens/category_confirmation_screen.dart';

void main() {
  final originalBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  final replacementBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQ'
    'd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAA'
    'AElFTkSuQmCC',
  );

  XFile buildImage({String name = 'test.png', Uint8List? bytes}) {
    return XFile.fromData(
      bytes ?? originalBytes,
      name: name,
      mimeType: 'image/png',
    );
  }

  AiPredictionModel validPrediction() {
    return AiPredictionModel.fromJson({
      'success': true,
      'aiPredictedCategory': 'pothole',
      'aiConfidence': 0.95,
      'severity': 'medium',
      'suggestedPriority': 'medium',
      'requiresManualSelection': false,
      'predictionId': 'test-camera-reference',
      'predictionExpiresIn': 600,
    }, requestStartedAt: DateTime.now());
  }

  Widget buildScreen({
    required ReportPhotoPicker picker,
    AiImagePredictor? predictor,
    ValueChanged<String>? onConfirmed,
  }) {
    return MaterialApp(
      home: AddReportScreen.preview(
        photoPicker: picker,
        predictor:
            predictor ??
            ({required imageBytes, required mimeType}) async {
              return validPrediction();
            },
        onPreviewConfirmed: onConfirmed ?? (_) {},
      ),
    );
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));

    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> closeScreen(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));

    await tester.pump();
  }

  group('Camera and image selection', () {
    testWidgets('Initially displays empty image state', (tester) async {
      await tester.pumpWidget(buildScreen(picker: (_) async => null));

      expect(find.byKey(const Key('report-image-empty')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Camera captures and previews image', (tester) async {
      ImageSource? selectedSource;

      await tester.pumpWidget(
        buildScreen(
          picker: (source) async {
            selectedSource = source;

            return buildImage();
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      expect(selectedSource, ImageSource.camera);

      expect(find.byKey(const Key('report-image-preview')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Gallery selects image', (tester) async {
      ImageSource? selectedSource;

      await tester.pumpWidget(
        buildScreen(
          picker: (source) async {
            selectedSource = source;

            return buildImage();
          },
        ),
      );

      await tapKey(tester, 'report-gallery-button');

      expect(selectedSource, ImageSource.gallery);

      expect(find.byKey(const Key('report-image-preview')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Cancelling camera leaves empty state', (tester) async {
      await tester.pumpWidget(buildScreen(picker: (_) async => null));

      await tapKey(tester, 'report-camera-button');

      expect(find.byKey(const Key('report-image-empty')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Cancelling retake preserves previous image', (tester) async {
      int calls = 0;

      await tester.pumpWidget(
        buildScreen(
          picker: (_) async {
            calls++;

            if (calls == 1) {
              return buildImage();
            }

            return null;
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      await tapKey(tester, 'report-camera-button');

      expect(calls, 2);

      expect(find.byKey(const Key('report-image-preview')), findsOneWidget);

      await closeScreen(tester);
    });

    // Check image identity and actual bytes instead of
    // relying on XFile.fromData filename behavior.
    testWidgets('Retake replaces selected file', (tester) async {
      int calls = 0;

      final firstImage = buildImage(name: 'first.png', bytes: originalBytes);

      final replacementImage = buildImage(
        name: 'replacement.png',
        bytes: replacementBytes,
      );

      await tester.pumpWidget(
        buildScreen(
          picker: (_) async {
            calls++;

            return calls == 1 ? firstImage : replacementImage;
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      await tapKey(tester, 'report-camera-button');

      await tapKey(tester, 'report-next-button');

      final screen = tester.widget<CategoryConfirmationScreen>(
        find.byType(CategoryConfirmationScreen),
      );

      expect(calls, 2);

      expect(screen.image, same(replacementImage));

      expect(screen.previewBytes, orderedEquals(replacementBytes));

      expect(screen.previewBytes, isNot(orderedEquals(originalBytes)));

      await closeScreen(tester);
    });

    testWidgets('Rejects empty image', (tester) async {
      await tester.pumpWidget(
        buildScreen(picker: (_) async => buildImage(bytes: Uint8List(0))),
      );

      await tapKey(tester, 'report-camera-button');

      expect(find.byKey(const Key('report-image-empty')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Rejects oversized image', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          picker: (_) async =>
              buildImage(bytes: Uint8List(5 * 1024 * 1024 + 1)),
        ),
      );

      await tapKey(tester, 'report-camera-button');

      expect(find.byKey(const Key('report-image-empty')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Handles camera failure safely', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          picker: (_) async {
            throw StateError('Camera unavailable');
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      expect(find.byKey(const Key('report-image-empty')), findsOneWidget);

      expect(tester.takeException(), isNull);

      await closeScreen(tester);
    });

    testWidgets('Prevents next step without image', (tester) async {
      int predictionCalls = 0;

      await tester.pumpWidget(
        buildScreen(
          picker: (_) async => null,
          predictor: ({required imageBytes, required mimeType}) async {
            predictionCalls++;

            return validPrediction();
          },
        ),
      );

      await tapKey(tester, 'report-next-button');

      expect(predictionCalls, 0);

      expect(find.byType(CategoryConfirmationScreen), findsNothing);

      await closeScreen(tester);
    });

    testWidgets('Disables navigation during image capture', (tester) async {
      final completer = Completer<XFile?>();

      await tester.pumpWidget(buildScreen(picker: (_) => completer.future));

      final cameraButton = find.byKey(const Key('report-camera-button'));

      await tester.ensureVisible(cameraButton);
      await tester.tap(cameraButton);
      await tester.pump();

      final nextButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('report-next-button')),
      );

      expect(nextButton.onPressed, isNull);

      completer.complete(buildImage());

      await tester.pumpAndSettle();

      await closeScreen(tester);
    });
  });

  group('Camera to AI integration', () {
    testWidgets('Sends original image bytes to prediction', (tester) async {
      int predictionCalls = 0;

      await tester.pumpWidget(
        buildScreen(
          picker: (_) async => buildImage(),
          predictor: ({required imageBytes, required mimeType}) async {
            predictionCalls++;

            expect(imageBytes, orderedEquals(originalBytes));

            expect(mimeType, 'image/png');

            return validPrediction();
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      await tapKey(tester, 'report-next-button');

      expect(predictionCalls, 1);

      expect(find.byType(CategoryConfirmationScreen), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Preserves complaint description', (tester) async {
      await tester.pumpWidget(buildScreen(picker: (_) async => buildImage()));

      await tapKey(tester, 'report-camera-button');

      final descriptionField = find.byKey(const Key('report-description'));

      await tester.ensureVisible(descriptionField);

      await tester.enterText(descriptionField, 'حفرة كبيرة في الطريق');

      await tapKey(tester, 'report-next-button');

      final screen = tester.widget<CategoryConfirmationScreen>(
        find.byType(CategoryConfirmationScreen),
      );

      expect(screen.description, 'حفرة كبيرة في الطريق');

      await closeScreen(tester);
    });

    testWidgets('Citizen confirms AI prediction', (tester) async {
      String? confirmedCategory;

      await tester.pumpWidget(
        buildScreen(
          picker: (_) async => buildImage(),
          onConfirmed: (category) {
            confirmedCategory = category;
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      await tapKey(tester, 'report-next-button');

      await tapKey(tester, 'confirm-category');

      expect(confirmedCategory, 'pothole');

      await closeScreen(tester);
    });

    testWidgets('AI failure allows manual classification', (tester) async {
      String? confirmedCategory;

      await tester.pumpWidget(
        buildScreen(
          picker: (_) async => buildImage(),
          predictor: ({required imageBytes, required mimeType}) async {
            throw const AiPredictionException(
              'تعذر الاتصال بالخادم',
              statusCode: 503,
            );
          },
          onConfirmed: (category) {
            confirmedCategory = category;
          },
        ),
      );

      await tapKey(tester, 'report-camera-button');

      await tapKey(tester, 'report-next-button');

      expect(find.byKey(const Key('ai-error')), findsOneWidget);

      await tapKey(tester, 'change-category');

      await tapKey(tester, 'category-garbage');

      await tapKey(tester, 'confirm-category');

      expect(confirmedCategory, 'garbage');

      await closeScreen(tester);
    });
  });
}
