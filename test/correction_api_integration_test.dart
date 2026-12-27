import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'package:city_issue_reporter/core/services/correction_request_api_service.dart';
import 'package:city_issue_reporter/core/services/report_service.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/features/complaints/widgets/city_correction_requests_panel.dart';

class FakeCorrectionApi extends CorrectionRequestApiService {
  int submitCount = 0;

  String? submittedReportId;
  String? submittedReasonType;
  String? submittedReason;

  Uint8List? submittedImage;

  CorrectionApiException? failure;

  Completer<void>? pendingSubmission;

  @override
  Future<CorrectionSubmissionResult> submitCorrectionRequest({
    required String reportId,
    required String reasonType,
    required String reason,
    Uint8List? imageBytes,
  }) async {
    submitCount++;

    submittedReportId = reportId;
    submittedReasonType = reasonType;
    submittedReason = reason;

    submittedImage = imageBytes;

    if (pendingSubmission != null) {
      await pendingSubmission!.future;
    }

    if (failure != null) {
      throw failure!;
    }

    return CorrectionSubmissionResult(
      reportId: reportId,
      requestId: 'AbCdEfGhIjKlMnOpQrSt',
      hasImage: imageBytes != null,
    );
  }
}

class FakeReportService implements ReportService {
  int submitCount = 0;

  @override
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  watchCorrectionRequests(String reportId) {
    return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
  }

  @override
  Future<void> submitCorrectionRequest({
    required String reportId,
    required String reasonType,
    required String reason,
  }) async {
    submitCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return super.noSuchMethod(invocation);
  }
}

class FakeCamera extends ImagePickerPlatform {
  XFile? nextImage;

  int captureCount = 0;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    captureCount++;

    return nextImage;
  }
}

void main() {
  late FakeCorrectionApi api;
  late FakeReportService service;
  late FakeCamera camera;

  late ImagePickerPlatform originalPlatform;

  final validImageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  final report = ReportModel(
    reportId: 'TEST-API-001',
    citizenId: 'test-citizen',
    cityId: 'amman',
    cityName: 'Amman',
    category: 'pothole',
    officialCategory: 'pothole',
    reviewStatus: 'approved',
    description: 'Correction API integration test',
    status: 'resolved',
    priority: 'medium',
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime(2026, 12, 14),
  );

  const captureKey = Key('capture-correction-evidence');

  const retakeKey = Key('retake-correction-evidence');

  const removeKey = Key('remove-correction-evidence');

  const explanation = 'البلاغ لم يتم إصلاحه حتى الآن';

  setUp(() {
    originalPlatform = ImagePickerPlatform.instance;

    api = FakeCorrectionApi();

    service = FakeReportService();

    camera = FakeCamera();

    ImagePickerPlatform.instance = camera;
  });

  tearDown(() {
    ImagePickerPlatform.instance = originalPlatform;
  });

  XFile createImage() {
    return XFile.fromData(
      validImageBytes,
      name: 'correction-evidence.png',
      mimeType: 'image/png',
    );
  }

  Future<void> buildPanel(
    WidgetTester tester, {
    bool enabled = true,
    bool employee = false,
  }) async {
    tester.view.devicePixelRatio = 1;

    tester.view.physicalSize = const Size(1000, 2000);

    addTearDown(tester.view.resetPhysicalSize);

    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,

        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: CityCorrectionRequestsPanel(
              reportId: report.reportId,
              report: report,
              isEmployee: employee,
              service: service,
              correctionApi: api,
              useCorrectionApi: enabled,
              onReportChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);

    await tester.tap(finder);

    await tester.pumpAndSettle();
  }

  Future<void> enterReason(
    WidgetTester tester, {
    String value = explanation,
  }) async {
    await tester.enterText(find.byType(TextFormField), value);

    await tester.pump();
  }

  String currentReason(WidgetTester tester) {
    final field = tester.widget<TextFormField>(find.byType(TextFormField));

    return field.controller!.text;
  }

  Future<void> attachImage(WidgetTester tester) async {
    camera.nextImage = createImage();

    await press(tester, find.byKey(captureKey));
  }

  Future<void> submit(WidgetTester tester) async {
    await press(tester, find.text('إرسال طلب التصحيح'));
  }

  group('Correction API citizen integration', () {
    testWidgets('Submits correction with attached image', (tester) async {
      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(api.submitCount, 1);

      expect(api.submittedReportId, report.reportId);

      expect(api.submittedReasonType, 'incorrect_status');

      expect(api.submittedReason, explanation);

      expect(api.submittedImage, orderedEquals(validImageBytes));

      expect(service.submitCount, 0);
    });

    testWidgets('Submits text-only correction through API', (tester) async {
      await buildPanel(tester);

      await enterReason(tester);

      await submit(tester);

      expect(api.submitCount, 1);

      expect(api.submittedImage, isNull);

      expect(api.submittedReason, explanation);

      expect(service.submitCount, 0);
    });

    testWidgets('Successful submission clears reason and image', (
      tester,
    ) async {
      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(currentReason(tester), isEmpty);

      expect(find.byKey(removeKey), findsNothing);

      expect(find.byKey(captureKey), findsOneWidget);

      expect(find.text('تم إرسال طلب التصحيح بنجاح'), findsOneWidget);
    });

    testWidgets('Upload failure preserves reason and evidence', (tester) async {
      api.failure = const CorrectionApiException(
        'تعذر رفع الصورة.',
        statusCode: 502,
      );

      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(api.submitCount, 1);

      expect(currentReason(tester), explanation);

      expect(find.byKey(removeKey), findsOneWidget);

      expect(find.byKey(retakeKey), findsOneWidget);

      expect(find.text('تعذر رفع الصورة.'), findsOneWidget);

      expect(service.submitCount, 0);
    });

    testWidgets('Permission error is displayed without losing data', (
      tester,
    ) async {
      api.failure = const CorrectionApiException(
        'ليس لديك صلاحية لتنفيذ هذا الإجراء.',
        statusCode: 403,
      );

      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(find.text('ليس لديك صلاحية لتنفيذ هذا الإجراء.'), findsOneWidget);

      expect(currentReason(tester), explanation);

      expect(find.byKey(removeKey), findsOneWidget);
    });

    testWidgets('Timeout warning preserves the original request', (
      tester,
    ) async {
      api.failure = const CorrectionApiException(
        'انتهت مهلة الاتصال. تحقق من قائمة طلباتك قبل إعادة الإرسال.',
      );

      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(
        find.textContaining('تحقق من قائمة طلباتك قبل إعادة الإرسال'),
        findsOneWidget,
      );

      expect(currentReason(tester), explanation);

      expect(find.byKey(removeKey), findsOneWidget);

      expect(api.submitCount, 1);
    });

    testWidgets('Allows explicit retry after upload failure', (tester) async {
      api.failure = const CorrectionApiException(
        'تعذر رفع الصورة.',
        statusCode: 502,
      );

      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(api.submitCount, 1);

      api.failure = null;

      await submit(tester);

      expect(api.submitCount, 2);

      expect(currentReason(tester), isEmpty);

      expect(find.byKey(removeKey), findsNothing);
    });

    testWidgets('Disables form and camera controls during upload', (
      tester,
    ) async {
      final completer = Completer<void>();

      api.pendingSubmission = completer;

      await buildPanel(tester);

      await enterReason(tester);

      await attachImage(tester);

      final submitFinder = find.text('إرسال طلب التصحيح');

      await tester.ensureVisible(submitFinder);

      await tester.tap(submitFinder);

      // Do not use pumpAndSettle while loading is active.
      await tester.pump();

      expect(api.submitCount, 1);

      expect(find.text('جاري إرسال الطلب...'), findsOneWidget);

      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      final button = tester.widget<FilledButton>(find.byType(FilledButton));

      expect(button.onPressed, isNull);

      final retake = tester.widget<OutlinedButton>(find.byKey(retakeKey));

      final remove = tester.widget<OutlinedButton>(find.byKey(removeKey));

      expect(retake.onPressed, isNull);

      expect(remove.onPressed, isNull);

      final field = tester.widget<TextFormField>(find.byType(TextFormField));

      expect(field.enabled, isFalse);

      completer.complete();

      await tester.pumpAndSettle();

      expect(api.submitCount, 1);

      expect(currentReason(tester), isEmpty);
    });

    testWidgets('Image cannot be submitted without explanation', (
      tester,
    ) async {
      await buildPanel(tester);

      await attachImage(tester);

      await submit(tester);

      expect(api.submitCount, 0);

      expect(service.submitCount, 0);

      expect(find.text('يرجى كتابة شرح المشكلة'), findsOneWidget);

      expect(find.byKey(removeKey), findsOneWidget);
    });

    testWidgets('Disabled API keeps legacy text-only submission', (
      tester,
    ) async {
      await buildPanel(tester, enabled: false);

      await enterReason(tester);

      await submit(tester);

      expect(service.submitCount, 1);

      expect(api.submitCount, 0);
    });

    testWidgets('Disabled API blocks submission with evidence', (tester) async {
      await buildPanel(tester, enabled: false);

      await enterReason(tester);

      await attachImage(tester);

      await submit(tester);

      expect(api.submitCount, 0);

      expect(service.submitCount, 0);

      expect(
        find.textContaining('إرسال الصور غير متاح حالياً.'),
        findsOneWidget,
      );
    });

    testWidgets('Employee cannot access citizen submission controls', (
      tester,
    ) async {
      await buildPanel(tester, employee: true);

      expect(find.byKey(captureKey), findsNothing);

      expect(find.text('إرسال طلب التصحيح'), findsNothing);

      expect(api.submitCount, 0);
    });
  });
}
