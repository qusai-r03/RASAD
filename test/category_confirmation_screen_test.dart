import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:city_issue_reporter/core/services/ai_prediction_service.dart';
import 'package:city_issue_reporter/core/services/ai_prediction_session.dart';
import 'package:city_issue_reporter/features/complaints/screens/location_confirmation_screen.dart';
import 'package:city_issue_reporter/models/ai_prediction_model.dart';
import 'package:city_issue_reporter/features/complaints/screens/category_confirmation_screen.dart';

void main() {
  final imageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  XFile buildImage() {
    return XFile.fromData(imageBytes, mimeType: 'image/png', name: 'test.png');
  }

  AiPredictionModel prediction({
    String? category = 'pothole',
    double confidence = 0.95,
    String severity = 'medium',
    String? priority = 'medium',
    bool manual = false,
    DateTime? startedAt,
  }) {
    return AiPredictionModel.fromJson({
      'success': true,
      'aiPredictedCategory': category,
      'aiConfidence': confidence,
      'severity': severity,
      'suggestedPriority': priority,
      'requiresManualSelection': manual,
      'predictionId': 'test-reference',
      'predictionExpiresIn': 600,
    }, requestStartedAt: startedAt ?? DateTime.now());
  }

  Widget buildPreview({
    required AiImagePredictor predictor,
    ValueChanged<String>? onConfirmed,
  }) {
    return MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,

      home: CategoryConfirmationScreen.preview(
        image: buildImage(),
        previewBytes: imageBytes,
        description: 'Test description',
        predictor: predictor,
        onPreviewConfirmed: onConfirmed ?? (_) {},
      ),
    );
  }

  Future<void> closeScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SizedBox.shrink(),
      ),
    );

    await tester.pump();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));

    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  // The destination starts a GPS lookup and may show an indeterminate
  // spinner. The navigation contract test only needs the route animation,
  // not a real device location or an idle destination.
  Future<void> confirmAndOpenGps(WidgetTester tester) async {
    final finder = find.byKey(const Key('confirm-category'));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool confirmEnabled(WidgetTester tester) {
    final button = tester.widget<ElevatedButton>(
      find.byKey(const Key('confirm-category')),
    );

    return button.onPressed != null;
  }

  group('Category confirmation AI preview', () {
    testWidgets('Displays prediction loading state', (tester) async {
      final completer = Completer<AiPredictionModel>();

      await tester.pumpWidget(
        buildPreview(
          predictor:
              ({required Uint8List imageBytes, required String mimeType}) {
                return completer.future;
              },
        ),
      );

      await tester.pump();

      expect(find.byKey(const Key('ai-loading')), findsOneWidget);

      expect(confirmEnabled(tester), false);

      completer.complete(prediction());

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai-loading')), findsNothing);

      await closeScreen(tester);
    });

    testWidgets('Preserves image bytes and detects PNG', (tester) async {
      int requests = 0;

      await tester.pumpWidget(
        buildPreview(
          predictor:
              ({
                required Uint8List imageBytes,
                required String mimeType,
              }) async {
                requests++;

                expect(imageBytes, orderedEquals(buildImageBytes()));

                expect(mimeType, 'image/png');

                return prediction();
              },
        ),
      );

      await tester.pumpAndSettle();

      expect(requests, 1);

      await closeScreen(tester);
    });

    testWidgets('Displays AI category confidence and priority', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction();
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai-predicted-category')), findsOneWidget);

      expect(find.text('نسبة الثقة: 95%'), findsOneWidget);

      expect(find.text('متوسطة'), findsOneWidget);

      expect(confirmEnabled(tester), true);

      await closeScreen(tester);
    });

    testWidgets('Supports damaged sidewalk prediction', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction(category: 'damaged_sidewalk');
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('الأرصفة المتضررة'), findsWidgets);

      expect(confirmEnabled(tester), true);

      await closeScreen(tester);
    });

    testWidgets('Supports stray dogs prediction', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction(category: 'stray_dogs');
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('الكلاب الضالة'), findsWidgets);

      await closeScreen(tester);
    });

    testWidgets('Citizen can confirm AI category', (tester) async {
      String? confirmedCategory;

      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction();
          },
          onConfirmed: (category) {
            confirmedCategory = category;
          },
        ),
      );

      await tester.pumpAndSettle();

      await tapKey(tester, 'confirm-category');

      expect(confirmedCategory, 'pothole');

      await closeScreen(tester);
    });

    testWidgets('Citizen can change AI category', (tester) async {
      String? confirmedCategory;

      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction();
          },
          onConfirmed: (category) {
            confirmedCategory = category;
          },
        ),
      );

      await tester.pumpAndSettle();

      await tapKey(tester, 'change-category');

      await tapKey(tester, 'category-garbage');

      await tapKey(tester, 'confirm-category');

      expect(confirmedCategory, 'garbage');

      await closeScreen(tester);
    });

    testWidgets('Low confidence requires manual selection', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction(confidence: 0.40, priority: null, manual: true);
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai-manual-required')), findsOneWidget);

      expect(confirmEnabled(tester), false);

      await tapKey(tester, 'change-category');

      await tapKey(tester, 'category-pothole');

      expect(confirmEnabled(tester), true);

      await closeScreen(tester);
    });

    testWidgets('Unknown category requires manual selection', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction(
              category: null,
              severity: 'unknown',
              priority: null,
              manual: true,
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('تصنيف غير معروف'), findsOneWidget);

      expect(confirmEnabled(tester), false);

      await closeScreen(tester);
    });
  });

  group('AI failure and retry', () {
    testWidgets('Allows manual selection after AI failure', (tester) async {
      String? confirmedCategory;

      await tester.pumpWidget(
        buildPreview(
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

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai-error')), findsOneWidget);

      await tapKey(tester, 'change-category');

      await tapKey(tester, 'category-garbage');

      await tapKey(tester, 'confirm-category');

      expect(confirmedCategory, 'garbage');

      await closeScreen(tester);
    });

    testWidgets('Retry only happens after citizen action', (tester) async {
      int requests = 0;

      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            requests++;

            if (requests == 1) {
              throw const AiPredictionException(
                'الخدمة غير متاحة',
                statusCode: 503,
              );
            }

            return prediction();
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(requests, 1);

      await tapKey(tester, 'ai-retry');

      expect(requests, 2);

      expect(find.byKey(const Key('ai-predicted-category')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Retry is disabled during cooldown', (tester) async {
      int requests = 0;

      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            requests++;

            throw const AiPredictionException(
              'يرجى المحاولة لاحقاً',
              statusCode: 429,
              retryAfterSeconds: 30,
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      final retry = tester.widget<OutlinedButton>(
        find.byKey(const Key('ai-retry')),
      );

      expect(retry.onPressed, isNull);
      expect(requests, 1);

      await closeScreen(tester);
    });

    testWidgets('Rejects already expired prediction', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction(
              startedAt: DateTime.now().subtract(const Duration(minutes: 11)),
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai-error')), findsOneWidget);

      expect(confirmEnabled(tester), false);

      await closeScreen(tester);
    });

    testWidgets('Disposal during prediction is safe', (tester) async {
      final completer = Completer<AiPredictionModel>();

      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) {
            return completer.future;
          },
        ),
      );

      await tester.pump();

      await closeScreen(tester);

      completer.complete(prediction());

      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  group('Integrated submission navigation', () {
    testWidgets('Real screen passes receipt and original image to GPS', (
      tester,
    ) async {
      final session = AiPredictionSession(
        imageBytes: imageBytes,
        mimeType: 'image/png',
        ownerId: 'citizen',
        currentOwnerProvider: () => 'citizen',
        predictor: ({required imageBytes, required mimeType}) async =>
            prediction(),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,

          home: CategoryConfirmationScreen(
            image: buildImage(),
            previewBytes: imageBytes,
            description: 'test',
            predictionSession: session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'change-category');
      await tapKey(tester, 'category-stray_dogs');
      await confirmAndOpenGps(tester);

      final gps = tester.widget<LocationConfirmationScreen>(
        find.byType(LocationConfirmationScreen),
      );
      expect(gps.category, 'stray_dogs');
      expect(gps.predictionId, 'test-reference');
      expect(gps.predictionExpiresAt, isNotNull);
      expect(gps.expectedOwnerId, 'citizen');
      expect(gps.image.mimeType, 'image/png');
      // XFile.fromData reads the immutable snapshot, not the camera path.
      expect(await gps.image.readAsBytes(), orderedEquals(imageBytes));
      await closeScreen(tester);
    });

    testWidgets('Manual selection navigates without a prediction ID', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,

          home: CategoryConfirmationScreen(
            image: buildImage(),
            previewBytes: imageBytes,
            description: '',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'change-category');
      await tapKey(tester, 'category-damaged_sidewalk');
      await confirmAndOpenGps(tester);
      final gps = tester.widget<LocationConfirmationScreen>(
        find.byType(LocationConfirmationScreen),
      );
      expect(gps.category, 'damaged_sidewalk');
      expect(gps.predictionId, isNull);
      expect(gps.severity, 'unknown');
      await closeScreen(tester);
    });
  });

  group('Existing application compatibility', () {
    testWidgets('Default screen never displays mock result', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,

          home: CategoryConfirmationScreen(
            image: buildImage(),
            previewBytes: imageBytes,
            description: '',
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('اختيار التصنيف يدوياً'), findsOneWidget);

      expect(find.byKey(const Key('ai-predicted-category')), findsNothing);

      expect(confirmEnabled(tester), false);

      await closeScreen(tester);
    });

    testWidgets('Default screen uses the four current categories', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,

          home: CategoryConfirmationScreen(
            image: buildImage(),
            previewBytes: imageBytes,
            description: '',
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tapKey(tester, 'change-category');

      expect(find.byKey(const Key('category-street_light')), findsNothing);

      expect(find.byKey(const Key('category-water_leak')), findsNothing);

      expect(find.byKey(const Key('category-stray_dogs')), findsOneWidget);
      expect(
        find.byKey(const Key('category-damaged_sidewalk')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('category-pothole')), findsOneWidget);
      expect(find.byKey(const Key('category-garbage')), findsOneWidget);

      await closeScreen(tester);
    });

    testWidgets('Screen supports RTL direction', (tester) async {
      await tester.pumpWidget(
        buildPreview(
          predictor: ({required imageBytes, required mimeType}) async {
            return prediction();
          },
        ),
      );

      await tester.pumpAndSettle();

      final context = tester.element(
        find.byKey(const Key('ai-predicted-category')),
      );

      expect(Directionality.of(context), TextDirection.rtl);

      await closeScreen(tester);
    });
  });
}

Uint8List buildImageBytes() {
  return base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );
}
