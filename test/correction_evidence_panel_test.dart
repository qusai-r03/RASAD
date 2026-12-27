import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/features/complaints/widgets/correction_evidence_panel.dart';

void main() {
  final validImageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
    'AAAAC0lEQVR42mP8/x8AAwMCAO+jR1sAAAAASUVORK5CYII=',
  );

  Widget buildPanel({ImageProvider<Object>? image}) {
    return MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,

      home: Scaffold(
        body: SingleChildScrollView(
          child: CorrectionEvidencePanel(image: image),
        ),
      ),
    );
  }

  testWidgets('Displays empty state when no image exists', (tester) async {
    await tester.pumpWidget(buildPanel());

    expect(find.byKey(const Key('correction_evidence_empty')), findsOneWidget);

    expect(find.text('لا توجد صورة مرفقة بهذا الطلب.'), findsOneWidget);

    expect(find.byKey(const Key('correction_evidence_expand')), findsNothing);
  });

  testWidgets('Displays image preview and expand button', (tester) async {
    await tester.pumpWidget(buildPanel(image: MemoryImage(validImageBytes)));

    await tester.pump();

    expect(find.byType(Image), findsOneWidget);

    expect(find.byKey(const Key('correction_evidence_expand')), findsOneWidget);

    expect(find.byKey(const Key('correction_evidence_empty')), findsNothing);
  });

  testWidgets('Opens full image viewer with zoom support', (tester) async {
    await tester.pumpWidget(buildPanel(image: MemoryImage(validImageBytes)));

    await tester.pump();

    await tester.tap(find.byKey(const Key('correction_evidence_expand')));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(InteractiveViewer), findsOneWidget);

    expect(find.text('يمكنك تكبير الصورة وتحريكها'), findsOneWidget);

    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );

    expect(viewer.minScale, 1);
    expect(viewer.maxScale, 5);

    await tester.tap(find.byTooltip('إغلاق'));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('Handles invalid image data', (tester) async {
    await tester.pumpWidget(
      buildPanel(image: MemoryImage(Uint8List.fromList([1, 2, 3, 4]))),
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });

    await tester.pump();

    expect(find.text('تعذر تحميل الصورة المرفقة.'), findsOneWidget);
  });

  testWidgets('Supports Arabic RTL direction', (tester) async {
    await tester.pumpWidget(buildPanel());

    final context = tester.element(find.text('الصورة التوضيحية المرفقة'));

    expect(Directionality.of(context), TextDirection.rtl);
  });
}
