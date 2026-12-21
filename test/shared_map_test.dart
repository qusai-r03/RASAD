import 'dart:async';

import 'package:city_issue_reporter/features/map/map_screen.dart';
import 'package:city_issue_reporter/features/map/shared_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const row = {
  'reportId': 'r',
  'reviewStatus': 'approved',
  'latitude': 32,
  'longitude': 35,
  'areaName': 'الجامعة',
  'officialCategory': 'pothole',
  'status': 'pending',
};
void main() {
  test('approved valid pins only', () {
    for (final field in [
      'reviewStatus',
      'status',
      'latitude',
      'longitude',
      'reportId',
    ]) {
      expect(MapPin.parse({...row, field: null}), isNull);
    }
    for (final v in [91, double.nan, double.infinity, '32', true]) {
      expect(MapPin.parse({...row, 'latitude': v}), isNull);
    }
    expect(MapPin.parse({...row, 'reviewStatus': 'rejected'}), isNull);
    expect(MapPin.parse({...row, 'reviewStatus': 'awaiting_review'}), isNull);
    expect(
      MapPin.parse({...row, 'officialCategory': null, 'category': 'garbage'})!
          .category,
      isEmpty,
    );
  });
  test('status colors and filters', () {
    expect(statusColors, {
      'pending': Colors.red,
      'in_progress': Colors.yellow,
      'resolved': Colors.green,
    });
    final p = MapPin.parse(row)!;
    expect(p.matches({'pending'}, {'pothole'}, 'جامعة'), isTrue);
    expect(p.matches({'pending'}, {}, 'حفر'), isTrue);
    expect(p.matches({'resolved'}, {}, ''), isFalse);
    expect(p.matches({'pending'}, {'garbage'}, ''), isFalse);
  });
  test('pagination deduplicates and stops loops', () async {
    final pins = await readMapPages(
      (c) async => {
        'items': [row],
        'next': c == null ? 'r' : null,
      },
    );
    expect(pins, hasLength(1));
    await expectLater(
      readMapPages((c) async => {'items': [], 'next': 'r'}),
      throwsFormatException,
    );
  });
  testWidgets('retry, select, search and reset on a narrow display', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(340, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var count = 0;
    final pending = Completer<List<MapPin>>();
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          viewerId: 'u',
          showTiles: false,
          loader: () async {
            if (count++ == 0) throw StateError('private');
            return pending.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.complete([MapPin.parse(row)!]);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_road_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('الجامعة'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج مطابقة'), findsOneWidget);
    await tester.tap(find.text('عرض الكل'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_road_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('تصفية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قيد الانتظار').last);
    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج مطابقة'), findsOneWidget);
  });
}
