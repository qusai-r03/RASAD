import 'package:city_issue_reporter/features/complaints/logic/correction_review_logic.dart';
import 'package:city_issue_reporter/features/complaints/widgets/correction_decision_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    Future<void> Function(CorrectionReviewDraft) submit, {
    CorrectionReason type = CorrectionReason.incorrectStatus,
    String requestStatus = 'pending',
    String status = 'resolved',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,

        home: Scaffold(
          body: SingleChildScrollView(
            child: CorrectionDecisionForm(
              requestId: 'COR-001',
              reportId: 'CMP-001',
              reasonType: type,
              requestStatus: requestStatus,
              complaintReviewStatus: 'approved',
              complaintStatus: status,
              onSubmit: submit,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('acceptance can explicitly reopen a resolved report', (
    tester,
  ) async {
    CorrectionReviewDraft? result;
    await mount(tester, (draft) async {
      result = draft;
    });
    await tap(tester, 'reopen-complaint');
    await tap(tester, 'accept-correction');
    await tap(tester, 'confirm-correction');
    expect(result?.decision, CorrectionDecision.accepted);
    expect(result?.reopenResolved, isTrue);
  });

  testWidgets('acceptance does not reopen by default', (tester) async {
    CorrectionReviewDraft? result;
    await mount(tester, (draft) async {
      result = draft;
    });
    await tap(tester, 'accept-correction');
    await tap(tester, 'confirm-correction');
    expect(result?.reopenResolved, isFalse);
  });

  testWidgets('rejection requires reason even when reopening is selected', (
    tester,
  ) async {
    CorrectionReviewDraft? result;
    await mount(tester, (draft) async {
      result = draft;
    });
    await tap(tester, 'reopen-complaint');
    await tap(tester, 'reject-correction');
    await tap(tester, 'confirm-correction');
    expect(result, isNull);
    expect(find.text('يرجى إدخال سبب الرفض.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('correction-decision-reason')),
      '  Insufficient evidence  ',
    );
    await tap(tester, 'confirm-correction');
    expect(result?.decision, CorrectionDecision.rejected);
    expect(result?.decisionReason, 'Insufficient evidence');
    expect(result?.reopenResolved, isFalse);
  });

  testWidgets('category request has no reopen option', (tester) async {
    await mount(tester, (_) async {}, type: CorrectionReason.incorrectCategory);
    expect(find.byKey(const Key('reopen-complaint')), findsNothing);
  });

  testWidgets('pending complaint has no reopen option', (tester) async {
    await mount(tester, (_) async {}, status: 'pending');
    expect(find.byKey(const Key('reopen-complaint')), findsNothing);
  });

  testWidgets('completed requests cannot be processed', (tester) async {
    await mount(tester, (_) async {}, requestStatus: 'accepted');
    expect(
      tester
          .widget<ElevatedButton>(find.byKey(const Key('accept-correction')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('reject-correction')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('cancel does not submit', (tester) async {
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
    });
    await tap(tester, 'accept-correction');
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('failure shows an error and allows retry', (tester) async {
    await mount(tester, (_) async {
      throw StateError('denied');
    });
    await tap(tester, 'accept-correction');
    await tap(tester, 'confirm-correction');
    expect(find.byKey(const Key('correction-error')), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(find.byKey(const Key('accept-correction')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('successful submission disables both decisions', (tester) async {
    await mount(tester, (_) async {});
    await tap(tester, 'accept-correction');
    await tap(tester, 'confirm-correction');
    expect(
      tester
          .widget<ElevatedButton>(find.byKey(const Key('accept-correction')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('reject-correction')))
          .onPressed,
      isNull,
    );
  });
}
