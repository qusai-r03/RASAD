import 'package:city_issue_reporter/features/complaints/logic/complaint_status_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy pending and awaiting_review map to awaiting review', () {
    for (final value in [null, 'pending', 'awaiting_review']) {
      expect(ComplaintStatusPolicy.parseReview(value),
          ComplaintReviewState.awaitingReview);
    }
  });
  test('approved and rejected parse separately', () {
    expect(ComplaintStatusPolicy.parseReview('approved'), ComplaintReviewState.approved);
    expect(ComplaintStatusPolicy.parseReview('rejected'), ComplaintReviewState.rejected);
  });
  test('unknown review state fails closed', () {
    expect(() => ComplaintStatusPolicy.parseReview('unknown'), throwsArgumentError);
  });
  test('legacy resolution spelling is supported', () {
    expect(ComplaintStatusPolicy.parseResolution(' In Progress '),
        ComplaintResolutionState.inProgress);
    expect(ComplaintStatusPolicy.parseResolution('in_progress'),
        ComplaintResolutionState.inProgress);
  });
  test('unknown resolution state fails closed', () {
    expect(() => ComplaintStatusPolicy.parseResolution('unknown'), throwsArgumentError);
  });
  test('canonical resolution values round trip', () {
    for (final state in ComplaintResolutionState.values) {
      expect(ComplaintStatusPolicy.parseResolution(
          ComplaintStatusPolicy.resolutionValue(state)), state);
    }
  });
  test('review transition matrix allows initial pending decisions only', () {
    for (final current in ComplaintReviewState.values) {
      for (final resolution in ComplaintResolutionState.values) {
        for (final target in ComplaintReviewState.values) {
          final expected = current == ComplaintReviewState.awaitingReview &&
              resolution == ComplaintResolutionState.pending &&
              target != ComplaintReviewState.awaitingReview;
          expect(ComplaintStatusPolicy.canReview(current: current,
              resolution: resolution, target: target), expected,
              reason: '$current / $resolution -> $target');
        }
      }
    }
  });
  test('resolution transition matrix permits only approved sequential progress', () {
    for (final review in ComplaintReviewState.values) {
      for (final current in ComplaintResolutionState.values) {
        for (final target in ComplaintResolutionState.values) {
          final expected = review == ComplaintReviewState.approved &&
              ((current == ComplaintResolutionState.pending &&
                target == ComplaintResolutionState.inProgress) ||
               (current == ComplaintResolutionState.inProgress &&
                target == ComplaintResolutionState.resolved));
          expect(ComplaintStatusPolicy.canChangeResolution(review: review,
              current: current, target: target), expected,
              reason: '$review / $current -> $target');
        }
      }
    }
  });
  test('normal progress cannot reopen resolved complaints', () {
    expect(ComplaintStatusPolicy.canChangeResolution(
      review: ComplaintReviewState.approved,
      current: ComplaintResolutionState.resolved,
      target: ComplaintResolutionState.inProgress), isFalse);
  });
  test('reopening status precondition is approved and resolved only', () {
    for (final review in ComplaintReviewState.values) {
      for (final current in ComplaintResolutionState.values) {
        expect(ComplaintStatusPolicy.canReopen(review: review, current: current),
          review == ComplaintReviewState.approved &&
            current == ComplaintResolutionState.resolved);
      }
    }
  });
}
