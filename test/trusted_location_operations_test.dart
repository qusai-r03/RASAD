import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/features/complaints/widgets/location_proposals_panel.dart';

void main() {
  const proposalId = 'AAAAAAAAAAAAAAAAAAAA';

  Map<String, dynamic> proposal({
    String? outcome,
    String status = 'pending_geographic_validation',
  }) {
    return {
      'proposalId': proposalId,
      'status': status,
      'validationOutcome': outcome,
      'originalLatitude': 31.95,
      'originalLongitude': 35.91,
      'proposedLatitude': 31.96,
      'proposedLongitude': 35.92,
      'reason': 'Incorrect map pin',
      'actorUid': 'employee1',
    };
  }

  Future<void> showPanel(
    WidgetTester tester,
    Map<String, dynamic> data, {
    Future<void> Function(String)? onValidate,
    Future<void> Function(String)? onApply,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LocationProposalsPanel(
              watch: () => Stream.value([data]),
              onValidate: onValidate,
              onApply: onApply,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Pending proposal can be validated', (tester) async {
    String? validatedId;

    await showPanel(
      tester,
      proposal(),
      onValidate: (id) async {
        validatedId = id;
      },
      onApply: (_) async {},
    );

    expect(find.text('Validate location'), findsOneWidget);
    expect(find.text('Apply official location'), findsNothing);

    await tester.ensureVisible(find.text('Validate location'));
    await tester.tap(find.text('Validate location'));
    await tester.pumpAndSettle();

    expect(validatedId, proposalId);
  });

  testWidgets('Same-city proposal requires application confirmation', (
    tester,
  ) async {
    String? appliedId;

    await showPanel(
      tester,
      proposal(outcome: 'validated_same_city'),
      onValidate: (_) async {},
      onApply: (id) async {
        appliedId = id;
      },
    );

    expect(find.text('Validate location'), findsNothing);
    expect(find.text('Apply official location'), findsOneWidget);

    await tester.ensureVisible(find.text('Apply official location'));
    await tester.tap(find.text('Apply official location'));
    await tester.pumpAndSettle();

    expect(appliedId, isNull);
    expect(find.text('Apply official location?'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(appliedId, proposalId);
  });

  testWidgets('Cancelling application does not execute correction', (
    tester,
  ) async {
    var calls = 0;

    await showPanel(
      tester,
      proposal(outcome: 'validated_same_city'),
      onApply: (_) async {
        calls++;
      },
    );

    await tester.ensureVisible(find.text('Apply official location'));
    await tester.tap(find.text('Apply official location'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(calls, 0);
  });

  for (final outcome in [
    'requires_transfer_review',
    'requires_geographic_review',
  ]) {
    testWidgets('$outcome cannot be applied', (tester) async {
      await showPanel(
        tester,
        proposal(outcome: outcome),
        onValidate: (_) async {},
        onApply: (_) async {},
      );

      expect(find.text('Apply official location'), findsNothing);
      expect(find.text('Validate location'), findsNothing);
    });
  }

  testWidgets('Applied proposals cannot be executed again', (tester) async {
    await showPanel(
      tester,
      proposal(outcome: 'validated_same_city', status: 'applied'),
      onValidate: (_) async {},
      onApply: (_) async {},
    );

    expect(find.text('Apply official location'), findsNothing);
    expect(find.text('Validate location'), findsNothing);
  });

  testWidgets('Read-only panel has no operation buttons', (tester) async {
    await showPanel(tester, proposal(outcome: 'validated_same_city'));

    expect(find.text('Apply official location'), findsNothing);
    expect(find.text('Validate location'), findsNothing);
  });

  testWidgets('Employee sees a safe message when validation fails', (
    tester,
  ) async {
    await showPanel(
      tester,
      proposal(),
      onValidate: (_) async {
        throw StateError('Backend unavailable');
      },
    );

    await tester.ensureVisible(find.text('Validate location'));
    await tester.tap(find.text('Validate location'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Unable to complete location action. Check permissions and refresh the report.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Backend unavailable'), findsNothing);

    expect(find.text('Apply official location'), findsNothing);
  });
}
