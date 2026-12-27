import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/features/complaints/widgets/location_proposals_panel.dart';

void main() {
  Future<void> render(
    WidgetTester tester,
    Stream<List<Map<String, dynamic>>> Function() watch,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LocationProposalsPanel(watch: watch)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Shows stored pending proposal without claiming correction', (
    tester,
  ) async {
    await render(
      tester,
      () => Stream.value([
        {
          'status': 'pending_geographic_validation',
          'originalLatitude': 31.9,
          'originalLongitude': 35.9,
          'proposedLatitude': 31.95,
          'proposedLongitude': 35.95,
          'reason': 'Incorrect pin',
          'actorUid': 'employee-a',
        },
      ]),
    );
    expect(find.text('Pending geographic validation'), findsOneWidget);
    expect(find.text('Original: 31.9, 35.9'), findsOneWidget);
    expect(find.text('Proposed: 31.95, 35.95'), findsOneWidget);
    expect(find.text('Reason: Incorrect pin'), findsOneWidget);
    expect(find.text('Actor: employee-a'), findsOneWidget);
  });

  testWidgets('Shows empty proposal history', (tester) async {
    await render(tester, () => Stream.value([]));
    expect(find.text('No location proposals yet.'), findsOneWidget);
  });

  testWidgets('Handles failed reads and retries', (tester) async {
    var attempts = 0;
    await render(tester, () {
      attempts++;
      if (attempts == 1) {
        return Stream<List<Map<String, dynamic>>>.error(StateError('denied'));
      }
      return Stream.value([]);
    });
    expect(find.text('Unable to load location proposals.'), findsOneWidget);
    expect(find.textContaining('denied'), findsNothing);
    await tester.tap(find.text('Retry proposals'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('No location proposals yet.'), findsOneWidget);
  });
}
