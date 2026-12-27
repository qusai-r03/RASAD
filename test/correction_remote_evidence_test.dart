import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/core/services/correction_request_api_service.dart';
import 'package:city_issue_reporter/features/complaints/widgets/correction_remote_evidence.dart';
import 'package:city_issue_reporter/features/complaints/widgets/correction_evidence_panel.dart';

class FakeEvidenceApi extends CorrectionRequestApiService {
  int requestCount = 0;

  String? lastReportId;
  String? lastRequestId;

  CorrectionApiException? failure;
  CorrectionImageResult? result;

  Completer<CorrectionImageResult>? pending;

  @override
  Future<CorrectionImageResult> getCorrectionImage({
    required String reportId,
    required String requestId,
  }) async {
    requestCount++;

    lastReportId = reportId;
    lastRequestId = requestId;

    if (pending != null) {
      return pending!.future;
    }

    if (failure != null) {
      throw failure!;
    }

    return result ??
        CorrectionImageResult(
          imageUrl: Uri.parse('https://example.com/correction-image.png'),
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        );
  }
}

void main() {
  late FakeEvidenceApi api;

  late StreamController<String?> sessionController;

  String? currentUid;

  const reportId = 'GD-003';
  const requestId = 'AbCdEfGhIjKlMnOpQrSt';

  const emptyKey = Key('correction_evidence_empty');
  const loadingKey = Key('remote_evidence_loading');
  const errorKey = Key('remote_evidence_error');
  const retryKey = Key('remote_evidence_retry');
  const disabledKey = Key('remote_evidence_disabled');
  const refreshKey = Key('remote_evidence_refresh');
  const expandKey = Key('correction_evidence_expand');

  const accessExpiredKey = Key('correction_evidence_access_expired');

  const sessionError = 'تغيرت جلسة تسجيل الدخول. افتح الطلب مجدداً.';

  final imageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkp'
    'AAAAEklEQVR4nGNkaGCAAyYGBmI4ABoEAIhjNExLAAAA'
    'AElFTkSuQmCC',
  );

  CorrectionImageResult validResult({
    Duration lifetime = const Duration(minutes: 5),
    String url = 'https://example.com/correction-image.png',
  }) {
    return CorrectionImageResult(
      imageUrl: Uri.parse(url),
      expiresAt: DateTime.now().add(lifetime),
    );
  }

  setUp(() {
    api = FakeEvidenceApi();

    currentUid = 'employee-amman-001';

    sessionController = StreamController<String?>.broadcast();
  });

  tearDown(() async {
    await sessionController.close();
  });

  void changeSession(String? uid) {
    currentUid = uid;

    sessionController.add(uid);
  }

  Widget buildPanel({
    bool hasImage = true,
    bool enabled = true,
    String selectedReportId = reportId,
    String selectedRequestId = requestId,
    ImageProvider<Object>? localImage,
  }) {
    return MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,

      home: Scaffold(
        body: SingleChildScrollView(
          child: CorrectionRemoteEvidence(
            reportId: selectedReportId,
            requestId: selectedRequestId,
            hasImage: hasImage,
            enabled: enabled,
            api: api,
            localImage: localImage,

            // Fake authentication session.
            sessionChanges: sessionController.stream,
            currentSession: () => currentUid,
          ),
        ),
      ),
    );
  }

  Future<void> loadPanel(
    WidgetTester tester, {
    bool hasImage = true,
    bool enabled = true,
    String selectedReportId = reportId,
    String selectedRequestId = requestId,
    ImageProvider<Object>? localImage,
  }) async {
    await tester.pumpWidget(
      buildPanel(
        hasImage: hasImage,
        enabled: enabled,
        selectedReportId: selectedReportId,
        selectedRequestId: selectedRequestId,
        localImage: localImage,
      ),
    );

    await tester.pump();
    await tester.pump();
  }

  Future<void> disposePanel(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(),
      ),
    );

    await tester.pump();
  }

  Future<void> openFullImage(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(expandKey));

    await tester.tap(find.byKey(expandKey));

    await tester.pump();

    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> closeFullImage(WidgetTester tester) async {
    await tester.tap(find.byTooltip('إغلاق'));

    await tester.pump();

    await tester.pump(const Duration(milliseconds: 400));
  }

  // ============================================
  // Original remote evidence regression tests.
  // ============================================

  group('Correction remote evidence', () {
    testWidgets('Text-only request displays empty state', (tester) async {
      await loadPanel(tester, hasImage: false);

      expect(find.byKey(emptyKey), findsOneWidget);

      expect(api.requestCount, 0);

      expect(find.byKey(expandKey), findsNothing);

      await disposePanel(tester);
    });

    testWidgets('Disabled API does not request image', (tester) async {
      await loadPanel(tester, enabled: false);

      expect(find.byKey(disabledKey), findsOneWidget);

      expect(api.requestCount, 0);

      await disposePanel(tester);
    });

    testWidgets('Local image does not require remote API', (tester) async {
      await loadPanel(tester, localImage: MemoryImage(imageBytes));

      expect(find.byType(CorrectionEvidencePanel), findsOneWidget);

      expect(find.byKey(expandKey), findsOneWidget);

      expect(api.requestCount, 0);

      await disposePanel(tester);
    });

    testWidgets('Loads image using correct report and request IDs', (
      tester,
    ) async {
      await loadPanel(tester);

      expect(api.requestCount, 1);

      expect(api.lastReportId, reportId);

      expect(api.lastRequestId, requestId);

      expect(find.byKey(refreshKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Displays loading while awaiting API response', (tester) async {
      final completer = Completer<CorrectionImageResult>();

      api.pending = completer;

      await loadPanel(tester);

      expect(find.byKey(loadingKey), findsOneWidget);

      expect(api.requestCount, 1);

      completer.complete(validResult());

      await tester.pump();
      await tester.pump();

      expect(find.byKey(loadingKey), findsNothing);

      expect(find.byKey(refreshKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Displays API permission error', (tester) async {
      api.failure = const CorrectionApiException(
        'ليس لديك صلاحية لتنفيذ هذا الإجراء.',
        statusCode: 403,
      );

      await loadPanel(tester);

      expect(find.byKey(errorKey), findsOneWidget);

      expect(find.text('ليس لديك صلاحية لتنفيذ هذا الإجراء.'), findsOneWidget);

      expect(find.byKey(retryKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Displays image not found error', (tester) async {
      api.failure = const CorrectionApiException(
        'الطلب أو الصورة غير موجودة.',
        statusCode: 404,
      );

      await loadPanel(tester);

      expect(find.text('الطلب أو الصورة غير موجودة.'), findsOneWidget);

      expect(find.byKey(errorKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Expired image URL is rejected', (tester) async {
      api.result = validResult(lifetime: const Duration(seconds: -1));

      await loadPanel(tester);

      expect(find.byKey(errorKey), findsOneWidget);

      expect(find.textContaining('انتهت صلاحية رابط الصورة'), findsOneWidget);

      expect(find.byKey(retryKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Retry requests a new image URL', (tester) async {
      api.failure = const CorrectionApiException(
        'تعذر استرجاع الصورة.',
        statusCode: 502,
      );

      await loadPanel(tester);

      expect(api.requestCount, 1);

      api.failure = null;

      await tester.tap(find.byKey(retryKey));

      await tester.pump();
      await tester.pump();

      expect(api.requestCount, 2);

      expect(find.byKey(errorKey), findsNothing);

      expect(find.byKey(refreshKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Manual refresh requests a new signed URL', (tester) async {
      await loadPanel(tester);

      expect(api.requestCount, 1);

      await tester.ensureVisible(find.byKey(refreshKey));

      await tester.tap(find.byKey(refreshKey));

      await tester.pump();
      await tester.pump();

      expect(api.requestCount, 2);

      await disposePanel(tester);
    });

    testWidgets('Changing request ID retrieves the new request image', (
      tester,
    ) async {
      await loadPanel(tester);

      expect(api.requestCount, 1);

      const nextRequestId = 'ZbCdEfGhIjKlMnOpQrSt';

      await loadPanel(tester, selectedRequestId: nextRequestId);

      expect(api.requestCount, 2);

      expect(api.lastRequestId, nextRequestId);

      await disposePanel(tester);
    });

    testWidgets('Changing to text-only request clears remote evidence', (
      tester,
    ) async {
      await loadPanel(tester);

      expect(api.requestCount, 1);

      await loadPanel(tester, hasImage: false);

      expect(find.byKey(emptyKey), findsOneWidget);

      expect(find.byKey(refreshKey), findsNothing);

      expect(api.requestCount, 1);

      await disposePanel(tester);
    });

    testWidgets('Old response is ignored after request changes', (
      tester,
    ) async {
      final oldResponse = Completer<CorrectionImageResult>();

      api.pending = oldResponse;

      await loadPanel(tester);

      expect(find.byKey(loadingKey), findsOneWidget);

      api.pending = null;

      await loadPanel(tester, hasImage: false);

      oldResponse.complete(validResult());

      await tester.pump();

      expect(find.byKey(emptyKey), findsOneWidget);

      expect(find.byKey(refreshKey), findsNothing);

      expect(api.requestCount, 1);

      await disposePanel(tester);
    });

    testWidgets('Disposing widget during image retrieval is safe', (
      tester,
    ) async {
      final completer = Completer<CorrectionImageResult>();

      api.pending = completer;

      await loadPanel(tester);

      await disposePanel(tester);

      completer.complete(validResult());

      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  // ============================================
  // New session and expiration security tests.
  // ============================================

  group('Correction evidence security', () {
    testWidgets('Unauthenticated session cannot request image', (tester) async {
      currentUid = null;

      await loadPanel(tester);

      expect(api.requestCount, 0);

      expect(find.text(sessionError), findsOneWidget);

      expect(find.byKey(expandKey), findsNothing);

      expect(find.byKey(retryKey), findsNothing);

      await disposePanel(tester);
    });

    testWidgets('Signing out removes protected image', (tester) async {
      await loadPanel(tester);

      expect(find.byKey(expandKey), findsOneWidget);

      changeSession(null);

      await tester.pump();
      await tester.pump();

      expect(find.byKey(expandKey), findsNothing);

      expect(find.byType(Image), findsNothing);

      expect(find.byKey(refreshKey), findsNothing);

      expect(find.text(sessionError), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Changing user invalidates previous image access', (
      tester,
    ) async {
      await loadPanel(tester);

      expect(api.requestCount, 1);

      changeSession('employee-irbid-002');

      await tester.pump();
      await tester.pump();

      expect(find.text(sessionError), findsOneWidget);

      expect(find.byKey(expandKey), findsNothing);

      expect(find.byKey(retryKey), findsNothing);

      expect(api.requestCount, 1);

      await disposePanel(tester);
    });

    testWidgets('Same user session event preserves current access', (
      tester,
    ) async {
      await loadPanel(tester);

      changeSession('employee-amman-001');

      await tester.pump();
      await tester.pump();

      expect(find.byKey(expandKey), findsOneWidget);

      expect(find.byKey(errorKey), findsNothing);

      expect(api.requestCount, 1);

      await disposePanel(tester);
    });

    testWidgets('Signing back in does not restore old screen access', (
      tester,
    ) async {
      await loadPanel(tester);

      changeSession(null);

      await tester.pump();

      changeSession('employee-amman-001');

      await tester.pump();
      await tester.pump();

      expect(find.text(sessionError), findsOneWidget);

      expect(find.byKey(expandKey), findsNothing);

      expect(find.byKey(retryKey), findsNothing);

      expect(api.requestCount, 1);

      await disposePanel(tester);
    });

    testWidgets('Response is ignored after session changes during retrieval', (
      tester,
    ) async {
      final completer = Completer<CorrectionImageResult>();

      api.pending = completer;

      await loadPanel(tester);

      expect(find.byKey(loadingKey), findsOneWidget);

      changeSession('another-employee');

      await tester.pump();

      completer.complete(validResult());

      await tester.pump();
      await tester.pump();

      expect(find.text(sessionError), findsOneWidget);

      expect(find.byKey(expandKey), findsNothing);

      expect(find.byKey(refreshKey), findsNothing);

      await disposePanel(tester);
    });

    testWidgets('Expiration timer hides image automatically', (tester) async {
      api.result = validResult(lifetime: const Duration(seconds: 2));

      await loadPanel(tester);

      expect(find.byKey(expandKey), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(find.byKey(expandKey), findsNothing);

      expect(find.byType(Image), findsNothing);

      expect(find.textContaining('انتهت صلاحية رابط الصورة'), findsOneWidget);

      expect(find.byKey(retryKey), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Expired image can be retrieved with a new signed URL', (
      tester,
    ) async {
      api.result = validResult(lifetime: const Duration(seconds: 2));

      await loadPanel(tester);

      await tester.pump(const Duration(seconds: 3));

      await tester.pump();

      expect(find.byKey(retryKey), findsOneWidget);

      api.result = validResult(url: 'https://example.com/fresh-image.png');

      await tester.tap(find.byKey(retryKey));

      await tester.pump();
      await tester.pump();

      expect(api.requestCount, 2);

      expect(find.byKey(errorKey), findsNothing);

      expect(find.byKey(expandKey), findsOneWidget);

      final panel = tester.widget<CorrectionEvidencePanel>(
        find.byType(CorrectionEvidencePanel),
      );

      expect(panel.image, isA<NetworkImage>());

      final provider = panel.image! as NetworkImage;

      expect(provider.url, 'https://example.com/fresh-image.png');

      await disposePanel(tester);
    });

    testWidgets('Signing out hides image in fullscreen viewer', (tester) async {
      await loadPanel(tester);

      await openFullImage(tester);

      expect(find.byType(InteractiveViewer), findsOneWidget);

      changeSession(null);

      await tester.pump();
      await tester.pump();

      expect(find.byType(InteractiveViewer), findsNothing);

      expect(find.byKey(accessExpiredKey), findsOneWidget);

      expect(find.byType(Image), findsNothing);

      await closeFullImage(tester);

      expect(find.text(sessionError), findsOneWidget);

      await disposePanel(tester);
    });

    testWidgets('Expiration hides image in fullscreen viewer', (tester) async {
      api.result = validResult(lifetime: const Duration(seconds: 5));

      await loadPanel(tester);

      await openFullImage(tester);

      expect(find.byType(InteractiveViewer), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));

      await tester.pump();

      expect(find.byType(InteractiveViewer), findsNothing);

      expect(find.byKey(accessExpiredKey), findsOneWidget);

      expect(find.byType(Image), findsNothing);

      await closeFullImage(tester);

      expect(find.byKey(retryKey), findsOneWidget);

      await disposePanel(tester);
    });
  });
}
