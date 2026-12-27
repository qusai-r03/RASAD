import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/features/complaints/widgets/city_audit_history_panel.dart';

void main() {
  testWidgets('retains earlier resolution in reopening audit', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CityAuditHistoryPanel(
            load: () async => [
              {
                'action': 'correction_accepted',
                'createdAt': DateTime(2026, 1, 2),
                'oldValues': {'complaintStatus': 'resolved'},
                'newValues': {
                  'complaintStatus': 'in_progress',
                  'reopened': true,
                },
              },
              {
                'action': 'resolution_changed',
                'createdAt': DateTime(2026, 1, 1),
                'oldValues': {'status': 'in_progress'},
                'newValues': {'status': 'resolved'},
              },
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Correction accepted — complaint reopened'),
      findsOneWidget,
    );
    expect(find.text('Status changed'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Status changed')).dy,
      lessThan(
        tester
            .getTopLeft(find.text('Correction accepted — complaint reopened'))
            .dy,
      ),
    );
    expect(
      find.text('complaintStatus: resolved → in_progress'),
      findsOneWidget,
    );
  });

  testWidgets('empty audit state and manual refresh', (tester) async {
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CityAuditHistoryPanel(
            load: () async {
              loads++;
              return [];
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No audit events yet.'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh audit history'));
    await tester.pumpAndSettle();
    expect(loads, 2);
  });

  testWidgets('shows audit read errors', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CityAuditHistoryPanel(
            load: () async => throw StateError('denied'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to load audit history. Try refreshing.'),
      findsOneWidget,
    );
  });
}
