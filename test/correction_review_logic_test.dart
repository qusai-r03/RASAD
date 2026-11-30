import 'package:city_issue_reporter/features/complaints/logic/correction_review_logic.dart';
import 'package:flutter_test/flutter_test.dart';

CorrectionReviewDraft draft({
  CorrectionReason type = CorrectionReason.incorrectStatus,
  CorrectionDecision decision = CorrectionDecision.accepted,
  String? reason,
  bool reopen = false,
  String requestId = 'COR-001',
  String reportId = 'CMP-001',
}) => CorrectionReviewDraft(
  requestId: requestId, reportId: reportId, reasonType: type,
  decision: decision, decisionReason: reason, reopenResolved: reopen,
);

CorrectionReviewOutcome evaluate(
  CorrectionReviewDraft value, {
  String requestStatus = 'pending',
  String linkedReportId = 'CMP-001',
  String reviewStatus = 'approved',
  String status = 'resolved',
}) => CorrectionReviewLogic.evaluate(
  draft: value, currentRequestStatus: requestStatus,
  linkedReportId: linkedReportId, complaintReviewStatus: reviewStatus,
  complaintStatus: status,
);

void main() {
  test('all four reason types can be accepted without automatic reopening', () {
    for (final type in CorrectionReason.values) {
      final result = evaluate(draft(type: type));
      expect(result.decision, CorrectionDecision.accepted);
      expect(result.complaintStatus, 'resolved');
      expect(result.reopened, isFalse);
    }
  });
  test('rejection requires a nonblank reason', () {
    for (final reason in [null, '', '   ']) {
      expect(() => evaluate(draft(decision: CorrectionDecision.rejected,
        reason: reason)), throwsArgumentError);
    }
  });
  test('rejection trims reason and preserves complaint status', () {
    final result = evaluate(draft(decision: CorrectionDecision.rejected,
      reason: '  Evidence insufficient  '));
    expect(result.decisionReason, 'Evidence insufficient');
    expect(result.complaintStatus, 'resolved');
    expect(result.reopened, isFalse);
  });
  test('accepted incorrect-status request can explicitly reopen resolved complaint', () {
    final result = evaluate(draft(reopen: true));
    expect(result.complaintStatus, 'in_progress');
    expect(result.reopened, isTrue);
  });
  test('other correction types cannot reopen resolved complaint', () {
    for (final type in CorrectionReason.values.where(
        (type) => type != CorrectionReason.incorrectStatus)) {
      expect(() => evaluate(draft(type: type, reopen: true)), throwsStateError);
    }
  });
  test('rejected request cannot reopen complaint', () {
    expect(() => evaluate(draft(decision: CorrectionDecision.rejected,
      reason: 'Invalid evidence', reopen: true)), throwsStateError);
  });
  test('nonresolved complaint cannot be reopened', () {
    for (final status in ['pending', 'in_progress', 'in progress']) {
      expect(() => evaluate(draft(reopen: true), status: status), throwsStateError);
    }
  });
  test('unapproved complaint cannot be reopened', () {
    for (final status in ['pending', 'awaiting_review', 'rejected']) {
      expect(() => evaluate(draft(reopen: true), reviewStatus: status), throwsStateError);
    }
  });
  test('processed requests cannot be reviewed again', () {
    for (final status in ['accepted', 'approved', 'rejected']) {
      expect(() => evaluate(draft(), requestStatus: status), throwsStateError);
    }
  });
  test('request cannot refer to a different complaint', () {
    expect(() => evaluate(draft(reportId: 'CMP-002')), throwsArgumentError);
  });
  test('blank request and report identifiers are rejected', () {
    expect(() => evaluate(draft(requestId: ' ')), throwsArgumentError);
    expect(() => evaluate(draft(reportId: ' '), linkedReportId: ' '), throwsArgumentError);
  });
  test('unknown complaint status is rejected', () {
    expect(() => evaluate(draft(), status: 'unknown'), throwsStateError);
  });
  test('legacy in progress status is preserved when not reopening', () {
    expect(evaluate(draft(), status: 'in progress').complaintStatus, 'in progress');
  });
}
