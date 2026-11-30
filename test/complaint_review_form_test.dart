import 'dart:async';

import 'package:city_issue_reporter/features/complaints/logic/complaint_review_draft.dart';
import 'package:city_issue_reporter/features/complaints/widgets/complaint_review_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mount(WidgetTester tester,
      Future<void> Function(ComplaintReviewDraft) submit,
      {String? category, String? priority, String status = 'awaiting_review'}) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: ComplaintReviewForm(reviewStatus: status, complaintStatus: 'pending',
        initialCategory: category, initialPriority: priority, onSubmit: submit),
    ))));
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('incomplete approval does not submit', (tester) async {
    var calls = 0;
    await mount(tester, (_) async { calls++; });
    await tap(tester, 'review-approve');
    expect(find.byKey(const Key('review-error')), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('approval submits category and priority together', (tester) async {
    ComplaintReviewDraft? result;
    await mount(tester, (draft) async { result = draft; },
      category: 'water_leak', priority: 'high');
    await tap(tester, 'review-approve');
    await tap(tester, 'confirm-review');
    expect(result?.decision, 'approved');
    expect(result?.officialCategory, 'water_leak');
    expect(result?.priority, 'high');
    expect(result?.rejectionReason, isNull);
  });

  testWidgets('rejection requires reason and trims it', (tester) async {
    ComplaintReviewDraft? result;
    await mount(tester, (draft) async { result = draft; });
    await tap(tester, 'review-reject');
    await tap(tester, 'confirm-review');
    expect(find.text('Enter a rejection reason.'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.byKey(const Key('rejection-reason')), '  Duplicate  ');
    await tap(tester, 'confirm-review');
    expect(result?.decision, 'rejected');
    expect(result?.rejectionReason, 'Duplicate');
    expect(result?.officialCategory, isNull);
  });

  testWidgets('cancel does not submit', (tester) async {
    var calls = 0;
    await mount(tester, (_) async { calls++; });
    await tap(tester, 'review-reject');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('failed update displays retryable error', (tester) async {
    await mount(tester, (_) async { throw StateError('denied'); },
      category: 'pothole', priority: 'medium');
    await tap(tester, 'review-approve');
    await tap(tester, 'confirm-review');
    expect(find.byKey(const Key('review-error')), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('review-approve'))).onPressed, isNotNull);
  });

  testWidgets('loading starts only after confirmation and blocks duplicate submission', (tester) async {
    final completion = Completer<void>();
    var calls = 0;
    await mount(tester, (_) {
      calls++;
      return completion.future;
    }, category: 'pothole', priority: 'medium');

    await tap(tester, 'review-approve');
    expect(find.byKey(const Key('review-saving')), findsNothing);
    expect(calls, 0);

    await tester.tap(find.byKey(const Key('confirm-review')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('review-saving')), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('review-approve'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('review-reject'))).onPressed, isNull);
    expect(calls, 1);

    completion.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('review-saving')), findsNothing);
  });

  testWidgets('already reviewed complaint disables both decisions', (tester) async {
    await mount(tester, (_) async {}, status: 'approved');
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('review-approve'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('review-reject'))).onPressed, isNull);
  });
}
