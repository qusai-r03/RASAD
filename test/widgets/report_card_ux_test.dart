import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/features/complaints/widgets/report_card.dart';

void main() {
  testWidgets(
    'report card shows readable status and priority and opens details',
    (tester) async {
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReportCard(
              reportId: 'DEMO-1',
              category: 'street_light',
              status: 'awaiting_review',
              date: '6/12/2026',
              priority: 'high',
              description: 'Broken light',
              onTap: () {
                opened = true;
              },
            ),
          ),
        ),
      );
      expect(find.text('Street lighting'), findsOneWidget);
      expect(find.text('Awaiting Review'), findsOneWidget);
      expect(find.text('High priority'), findsOneWidget);
      await tester.tap(find.text('Street lighting'));
      expect(opened, isTrue);
    },
  );
}
