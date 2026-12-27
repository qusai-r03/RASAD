import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:city_issue_reporter/features/complaints/screens/add_report_screen.dart';
import 'package:city_issue_reporter/features/complaints/screens/category_confirmation_screen.dart';
import 'package:city_issue_reporter/models/ai_prediction_model.dart';

void main() {
  final imageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  AiPredictionModel createPrediction() {
    return AiPredictionModel.fromJson({
      'success': true,
      'aiPredictedCategory': 'pothole',
      'aiConfidence': 0.95,
      'severity': 'high',
      'suggestedPriority': 'high',
      'requiresManualSelection': false,
      'predictionId': 'responsive-test-prediction',
      'predictionExpiresIn': 600,
    }, requestStartedAt: DateTime.now());
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();

    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  void expectRtl(WidgetTester tester, Finder finder) {
    expect(Directionality.of(tester.element(finder)), TextDirection.rtl);
  }

  Future<void> verifyReportingFlow(
    WidgetTester tester, {
    required Size screenSize,
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(screenSize);

    addTearDown(() => tester.binding.setSurfaceSize(null));

    int predictionCalls = 0;

    final confirmed = <String>[];

    final photo = XFile.fromData(
      Uint8List.fromList(imageBytes),
      name: 'report.png',
      mimeType: 'image/png',
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,

        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: AddReportScreen.preview(
          photoPicker: (_) async => photo,
          predictor: ({required imageBytes, required mimeType}) async {
            predictionCalls++;

            return createPrediction();
          },
          onPreviewConfirmed: confirmed.add,
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Camera screen must use Arabic RTL direction.
    final cameraButton = find.byKey(const Key('report-camera-button'));

    expect(cameraButton, findsOneWidget);
    expectRtl(tester, cameraButton);
    expect(tester.takeException(), isNull);

    await tapVisible(tester, cameraButton);

    expect(find.byKey(const Key('report-image-preview')), findsOneWidget);

    // Verify Arabic descriptions.
    final description = find.byKey(const Key('report-description'));

    await tester.ensureVisible(description);

    await tester.enterText(
      description,
      'توجد حفرة كبيرة في الطريق أمام الجامعة',
    );

    final descriptionField = tester.widget<TextField>(description);

    expect(
      descriptionField.controller!.text,
      'توجد حفرة كبيرة في الطريق أمام الجامعة',
    );

    expectRtl(tester, description);

    FocusManager.instance.primaryFocus?.unfocus();

    await tester.pumpAndSettle();

    // Navigate to category confirmation.
    await tapVisible(tester, find.byKey(const Key('report-next-button')));

    expect(find.byType(CategoryConfirmationScreen), findsOneWidget);

    expect(predictionCalls, 1);

    final confidence = find.byKey(const Key('ai-confidence'));

    expect(confidence, findsOneWidget);
    expectRtl(tester, confidence);

    expect(tester.widget<Text>(confidence).data, 'نسبة الثقة: 95%');

    expect(find.byKey(const Key('ai-priority')), findsOneWidget);

    expect(find.byKey(const Key('ai-predicted-category')), findsOneWidget);

    expect(tester.takeException(), isNull);

    // The user must be able to change the AI category.
    await tapVisible(tester, find.byKey(const Key('change-category')));

    final damagedSidewalk = find.byKey(const Key('category-damaged_sidewalk'));

    expect(damagedSidewalk, findsOneWidget);
    expectRtl(tester, damagedSidewalk);

    await tapVisible(tester, damagedSidewalk);

    final selectedCategory = find.byKey(const Key('citizen-selected-category'));

    expect(tester.widget<Text>(selectedCategory).data, 'الأرصفة المتضررة');

    final confirmButton = find.byKey(const Key('confirm-category'));

    expectRtl(tester, confirmButton);

    expect(tester.widget<ElevatedButton>(confirmButton).onPressed, isNotNull);

    await tapVisible(tester, confirmButton);

    expect(confirmed, ['damaged_sidewalk']);

    // Changing the category must not request new analysis.
    expect(predictionCalls, 1);

    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pump();
  }

  group('Arabic RTL and responsive reporting UI', () {
    testWidgets('Small phone 320 x 640', (tester) async {
      await verifyReportingFlow(tester, screenSize: const Size(320, 640));
    });

    testWidgets('Standard phone 360 x 800', (tester) async {
      await verifyReportingFlow(tester, screenSize: const Size(360, 800));
    });

    testWidgets('Large phone 412 x 915', (tester) async {
      await verifyReportingFlow(tester, screenSize: const Size(412, 915));
    });

    testWidgets('Landscape screen 740 x 360', (tester) async {
      await verifyReportingFlow(tester, screenSize: const Size(740, 360));
    });

    testWidgets('Arabic UI with increased text scale', (tester) async {
      await verifyReportingFlow(
        tester,
        screenSize: const Size(360, 800),
        textScale: 1.5,
      );
    });
  });
}
