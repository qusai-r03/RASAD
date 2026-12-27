import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:city_issue_reporter/core/services/ai_prediction_session.dart';
import 'package:city_issue_reporter/features/complaints/screens/category_confirmation_screen.dart';
import 'package:city_issue_reporter/models/ai_prediction_model.dart';

void main() {
  final imageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  AiPredictionModel createPrediction({
    String id = 'prediction-1',
    String? category = 'pothole',
    double confidence = 0.95,
    DateTime? startedAt,
    bool manual = false,
  }) {
    return AiPredictionModel.fromJson({
      'success': true,
      'aiPredictedCategory': category,
      'aiConfidence': confidence,
      'severity': manual ? 'unknown' : 'high',
      'suggestedPriority': manual ? null : 'high',
      'requiresManualSelection': manual,
      'predictionId': id,
      'predictionExpiresIn': 600,
    }, requestStartedAt: startedAt ?? DateTime.now());
  }

  Future<void> mountScreen(
    WidgetTester tester, {
    required AiImagePredictor predictor,
    required ValueChanged<String> onConfirmed,
    AiPredictionSession? session,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));

    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,

        home: CategoryConfirmationScreen.preview(
          image: XFile.fromData(
            Uint8List.fromList(imageBytes),
            name: 'report.png',
            mimeType: 'image/png',
          ),
          previewBytes: Uint8List.fromList(imageBytes),
          description: 'Test report',
          predictor: predictor,
          onPreviewConfirmed: onConfirmed,
          predictionSession: session,
        ),
      ),
    );

    await tester.pump();

    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> chooseCategory(WidgetTester tester, String category) async {
    final picker = find.byKey(const Key('change-category'));

    await tester.ensureVisible(picker);
    await tester.tap(picker);

    await tester.pump();

    await tester.pump(const Duration(milliseconds: 400));

    final option = find.byKey(ValueKey('category-$category'));

    expect(option, findsOneWidget);

    await tester.tap(option);

    await tester.pump();

    await tester.pump(const Duration(milliseconds: 400));
  }

  bool canConfirm(WidgetTester tester) {
    final button = tester.widget<ElevatedButton>(
      find.byKey(const Key('confirm-category')),
    );

    return button.onPressed != null;
  }

  Future<void> confirmCategory(WidgetTester tester) async {
    final button = find.byKey(const Key('confirm-category'));

    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  String? selectedCategoryLabel(WidgetTester tester) {
    return tester
        .widget<Text>(find.byKey(const Key('citizen-selected-category')))
        .data;
  }

  group('AI prediction edge cases', () {
    testWidgets('Manual selection during analysis is preserved', (
      tester,
    ) async {
      final response = Completer<AiPredictionModel>();

      final confirmed = <String>[];

      await mountScreen(
        tester,
        predictor: ({required imageBytes, required mimeType}) {
          return response.future;
        },
        onConfirmed: confirmed.add,
        settle: false,
      );

      expect(find.byKey(const Key('ai-loading')), findsOneWidget);

      await chooseCategory(tester, 'garbage');

      expect(selectedCategoryLabel(tester), 'النفايات');

      // Confirmation waits until analysis completes.
      expect(canConfirm(tester), isFalse);

      response.complete(createPrediction(category: 'pothole'));

      await tester.pumpAndSettle();

      // The AI must not overwrite the citizen's choice.
      expect(selectedCategoryLabel(tester), 'النفايات');

      expect(canConfirm(tester), isTrue);

      await confirmCategory(tester);

      expect(confirmed, ['garbage']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Expired API response allows manual classification', (
      tester,
    ) async {
      final confirmed = <String>[];

      await mountScreen(
        tester,
        predictor: ({required imageBytes, required mimeType}) async {
          return createPrediction(
            startedAt: DateTime.now().subtract(const Duration(seconds: 601)),
          );
        },
        onConfirmed: confirmed.add,
      );

      expect(find.byKey(const Key('ai-error')), findsOneWidget);

      expect(find.byKey(const Key('ai-predicted-category')), findsNothing);

      expect(canConfirm(tester), isFalse);

      await chooseCategory(tester, 'damaged_sidewalk');

      expect(canConfirm(tester), isTrue);

      await confirmCategory(tester);

      expect(confirmed, ['damaged_sidewalk']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Invalidated session cannot confirm cached category', (
      tester,
    ) async {
      final confirmed = <String>[];

      Future<AiPredictionModel> predictor({
        required Uint8List imageBytes,
        required String mimeType,
      }) async {
        return createPrediction();
      }

      final session = AiPredictionSession(
        imageBytes: imageBytes,
        mimeType: 'image/png',
        ownerId: 'test-citizen',
        currentOwnerProvider: () => 'test-citizen',
        predictor: predictor,
      );

      await mountScreen(
        tester,
        predictor: predictor,
        onConfirmed: confirmed.add,
        session: session,
      );

      expect(canConfirm(tester), isTrue);
      expect(session.hasValidPrediction, isTrue);

      // Simulate a session becoming invalid before confirmation.
      final confirmButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('confirm-category')),
      );

      session.invalidate();

      confirmButton.onPressed!();

      await tester.pumpAndSettle();

      expect(confirmed, isEmpty);
      expect(session.predictionId, isNull);
      expect(canConfirm(tester), isFalse);

      expect(find.byKey(const Key('ai-session-invalidated')), findsOneWidget);
    });

    testWidgets('Invalidation during pending analysis rejects result', (
      tester,
    ) async {
      final response = Completer<AiPredictionModel>();

      final confirmed = <String>[];

      Future<AiPredictionModel> predictor({
        required Uint8List imageBytes,
        required String mimeType,
      }) {
        return response.future;
      }

      final session = AiPredictionSession(
        imageBytes: imageBytes,
        mimeType: 'image/png',
        ownerId: 'test-citizen',
        currentOwnerProvider: () => 'test-citizen',
        predictor: predictor,
      );

      await mountScreen(
        tester,
        predictor: predictor,
        onConfirmed: confirmed.add,
        session: session,
        settle: false,
      );

      expect(session.isAnalyzing, isTrue);

      session.invalidate();

      response.complete(createPrediction());

      await tester.pumpAndSettle();

      expect(session.predictionId, isNull);
      expect(confirmed, isEmpty);
      expect(canConfirm(tester), isFalse);

      expect(find.byKey(const Key('ai-session-invalidated')), findsOneWidget);

      expect(find.byKey(const Key('ai-predicted-category')), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('Expired cached session requires explicit retry', (
      tester,
    ) async {
      DateTime now = DateTime.now();

      int calls = 0;

      Future<AiPredictionModel> predictor({
        required Uint8List imageBytes,
        required String mimeType,
      }) async {
        calls++;

        return createPrediction(id: 'prediction-$calls', startedAt: now);
      }

      final session = AiPredictionSession(
        imageBytes: imageBytes,
        mimeType: 'image/png',
        ownerId: 'test-citizen',
        currentOwnerProvider: () => 'test-citizen',
        predictor: predictor,
        clock: () => now,
      );

      await session.analyze();

      expect(calls, 1);

      now = now.add(const Duration(seconds: 601));

      await mountScreen(
        tester,
        predictor: predictor,
        onConfirmed: (_) {},
        session: session,
      );

      // Opening the screen must not create another request.
      expect(calls, 1);
      expect(session.predictionId, isNull);
      expect(canConfirm(tester), isFalse);

      expect(find.byKey(const Key('ai-error')), findsOneWidget);

      final retry = find.byKey(const Key('ai-retry'));

      await tester.ensureVisible(retry);
      await tester.tap(retry);

      await tester.pumpAndSettle();

      expect(calls, 2);

      expect(session.predictionId, 'prediction-2');

      expect(canConfirm(tester), isTrue);

      expect(find.byKey(const Key('ai-error')), findsNothing);
    });

    testWidgets(
      'Unknown category requires manual selection even with high confidence',
      (tester) async {
        final confirmed = <String>[];

        await mountScreen(
          tester,
          predictor: ({required imageBytes, required mimeType}) async {
            return createPrediction(
              category: null,
              confidence: 0.95,
              manual: true,
            );
          },
          onConfirmed: confirmed.add,
        );

        expect(find.byKey(const Key('ai-manual-required')), findsOneWidget);

        expect(canConfirm(tester), isFalse);

        expect(selectedCategoryLabel(tester), 'لم يتم اختيار التصنيف');

        await chooseCategory(tester, 'stray_dogs');

        expect(canConfirm(tester), isTrue);

        await confirmCategory(tester);

        expect(confirmed, ['stray_dogs']);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
