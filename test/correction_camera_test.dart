import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

// Used only to mock the existing image_picker dependency.
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'package:city_issue_reporter/core/services/report_service.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/features/complaints/widgets/city_correction_requests_panel.dart';

class FakeCamera extends ImagePickerPlatform {
  XFile? nextImage;
  bool shouldThrow = false;

  int captureCount = 0;

  ImageSource? lastSource;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    captureCount++;
    lastSource = source;

    if (shouldThrow) {
      throw StateError('Camera unavailable');
    }

    return nextImage;
  }
}

class FakeReportService implements ReportService {
  int submitCount = 0;

  String? submittedReportId;
  String? submittedReasonType;
  String? submittedReason;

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

    submittedReportId = reportId;
    submittedReasonType = reasonType;
    submittedReason = reason;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return super.noSuchMethod(invocation);
  }
}

void main() {
  late FakeCamera camera;
  late FakeReportService service;
  late ImagePickerPlatform originalPlatform;

  final validImageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  final report = ReportModel(
    reportId: 'TEST-CAMERA-001',
    citizenId: 'test-citizen',
    cityId: 'amman',
    cityName: 'Amman',
    category: 'pothole',
    officialCategory: 'pothole',
    reviewStatus: 'approved',
    description: 'Camera evidence test',
    status: 'resolved',
    priority: 'medium',
    latitude: 31.95,
    longitude: 35.91,
    createdAt: DateTime(2026, 12, 14),
  );

  const captureKey = Key('capture-correction-evidence');

  const retakeKey = Key('retake-correction-evidence');

  const removeKey = Key('remove-correction-evidence');

  setUp(() {
    originalPlatform = ImagePickerPlatform.instance;

    camera = FakeCamera();

    service = FakeReportService();

    ImagePickerPlatform.instance = camera;
  });

  tearDown(() {
    ImagePickerPlatform.instance = originalPlatform;
  });

  XFile createImage() {
    return XFile.fromData(
      validImageBytes,
      name: 'test-evidence.png',
      mimeType: 'image/png',
    );
  }

  Future<void> buildPanel(
    WidgetTester tester, {
    bool isEmployee = false,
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
              isEmployee: isEmployee,
              service: service,
              // Explicitly exercise the legacy camera submission rules.
              useCorrectionApi: false,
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

    await tester.pump();

    await tester.pumpAndSettle();
  }

  group('Correction camera evidence', () {
    testWidgets('Citizen can access camera evidence', (tester) async {
      await buildPanel(tester);

      expect(find.byKey(captureKey), findsOneWidget);

      expect(find.byKey(removeKey), findsNothing);
    });

    testWidgets('Employee cannot access citizen camera', (tester) async {
      await buildPanel(tester, isEmployee: true);

      expect(find.byKey(captureKey), findsNothing);

      expect(camera.captureCount, 0);
    });

    testWidgets('Uses camera instead of gallery', (tester) async {
      camera.nextImage = createImage();

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      expect(camera.captureCount, 1);

      expect(camera.lastSource, ImageSource.camera);

      expect(find.byType(Image), findsOneWidget);

      expect(find.byKey(retakeKey), findsOneWidget);
    });

    testWidgets('Cancelling camera keeps empty state', (tester) async {
      camera.nextImage = null;

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      expect(camera.captureCount, 1);

      expect(find.byKey(captureKey), findsOneWidget);

      expect(find.byKey(removeKey), findsNothing);

      expect(find.byType(Image), findsNothing);
    });

    testWidgets('Allows retaking and removing image', (tester) async {
      camera.nextImage = createImage();

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      await press(tester, find.byKey(retakeKey));

      expect(camera.captureCount, 2);

      await press(tester, find.byKey(removeKey));

      expect(find.byKey(captureKey), findsOneWidget);

      expect(find.byType(Image), findsNothing);
    });

    testWidgets('Cancelling retake preserves previous image', (tester) async {
      camera.nextImage = createImage();

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      camera.nextImage = null;

      await press(tester, find.byKey(retakeKey));

      expect(camera.captureCount, 2);

      expect(find.byKey(removeKey), findsOneWidget);

      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('Rejects image larger than five MiB', (tester) async {
      camera.nextImage = XFile.fromData(
        Uint8List(5 * 1024 * 1024 + 1),
        name: 'oversized.png',
        mimeType: 'image/png',
      );

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      expect(
        find.text('حجم الصورة غير صالح. الحد الأقصى 5 ميغابايت.'),
        findsOneWidget,
      );

      expect(find.byKey(removeKey), findsNothing);
    });

    testWidgets('Rejects empty image data', (tester) async {
      camera.nextImage = XFile.fromData(
        Uint8List(0),
        name: 'empty.png',
        mimeType: 'image/png',
      );

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      expect(
        find.text('حجم الصورة غير صالح. الحد الأقصى 5 ميغابايت.'),
        findsOneWidget,
      );

      expect(find.byKey(removeKey), findsNothing);
    });

    testWidgets('Handles camera failure', (tester) async {
      camera.shouldThrow = true;

      await buildPanel(tester);

      await press(tester, find.byKey(captureKey));

      expect(
        find.text('تعذر التقاط الصورة. تحقق من صلاحيات الكاميرا وحاول مجدداً.'),
        findsOneWidget,
      );

      expect(find.byKey(captureKey), findsOneWidget);
    });

    testWidgets('Blocks submission with attached evidence', (tester) async {
      camera.nextImage = createImage();

      await buildPanel(tester);

      await tester.enterText(find.byType(TextFormField), 'اختبار إرفاق صورة');

      await press(tester, find.byKey(captureKey));

      await press(tester, find.text('إرسال طلب التصحيح'));

      expect(service.submitCount, 0);

      expect(
        find.textContaining('إرسال الصور غير متاح حالياً.'),
        findsOneWidget,
      );
    });

    testWidgets('Allows submission without evidence', (tester) async {
      await buildPanel(tester);

      await tester.enterText(
        find.byType(TextFormField),
        'اختبار طلب تصحيح بدون صورة',
      );

      await press(tester, find.text('إرسال طلب التصحيح'));

      expect(service.submitCount, 1);

      expect(service.submittedReportId, report.reportId);

      expect(service.submittedReasonType, 'incorrect_status');

      expect(service.submittedReason, 'اختبار طلب تصحيح بدون صورة');
    });

    testWidgets('Removing evidence preserves reason and allows submission', (
      tester,
    ) async {
      camera.nextImage = createImage();

      await buildPanel(tester);

      await tester.enterText(
        find.byType(TextFormField),
        'اختبار حذف الصورة وإرسال الطلب',
      );

      await press(tester, find.byKey(captureKey));

      await press(tester, find.text('إرسال طلب التصحيح'));

      expect(service.submitCount, 0);

      await press(tester, find.byKey(removeKey));

      expect(find.textContaining('إرسال الصور غير متاح حالياً.'), findsNothing);

      final field = tester.widget<TextFormField>(find.byType(TextFormField));

      expect(field.controller!.text, 'اختبار حذف الصورة وإرسال الطلب');

      await press(tester, find.text('إرسال طلب التصحيح'));

      expect(service.submitCount, 1);

      expect(service.submittedReason, 'اختبار حذف الصورة وإرسال الطلب');
    });
  });
}
