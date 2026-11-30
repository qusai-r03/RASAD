import 'package:city_issue_reporter/features/complaints/logic/complaint_review_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Complaint review draft', () {
    test('all four categories and three priorities can be approved', () {
      for (final category in ComplaintReviewDraft.categories) {
        for (final priority in ComplaintReviewDraft.priorities) {
          expect(ComplaintReviewDraft(decision: 'approved',
            officialCategory: category, priority: priority).validate(), isEmpty);
        }
      }
    });
    test('approval requires category and priority', () {
      expect(const ComplaintReviewDraft(decision: 'approved').validate(), hasLength(2));
    });
    test('approval rejects unknown category', () {
      expect(const ComplaintReviewDraft(decision: 'approved',
        officialCategory: 'unknown', priority: 'low').validate(), hasLength(1));
    });
    test('approval rejects unknown priority', () {
      expect(const ComplaintReviewDraft(decision: 'approved',
        officialCategory: 'pothole', priority: 'critical').validate(), hasLength(1));
    });
    test('approval cannot contain rejection reason', () {
      expect(const ComplaintReviewDraft(decision: 'approved',
        officialCategory: 'pothole', priority: 'low',
        rejectionReason: 'Duplicate').validate(), hasLength(1));
    });
    test('rejection accepts a nonblank reason', () {
      expect(const ComplaintReviewDraft(decision: 'rejected',
        rejectionReason: 'Duplicate').validate(), isEmpty);
    });
    test('rejection requires a nonblank reason', () {
      for (final reason in [null, '', '   ']) {
        expect(ComplaintReviewDraft(decision: 'rejected',
          rejectionReason: reason).validate(), hasLength(1));
      }
    });
    test('unknown decision is invalid', () {
      expect(const ComplaintReviewDraft(decision: 'pending').validate(), hasLength(1));
    });
  });
  group('Location correction draft', () {
    test('valid coordinates and reason are accepted', () {
      expect(const ComplaintLocationCorrectionDraft(latitude: 32.55,
        longitude: 35.85, reason: 'Incorrect marker').validate(), isEmpty);
    });
    test('blank reason is rejected', () {
      expect(const ComplaintLocationCorrectionDraft(latitude: 32.55,
        longitude: 35.85, reason: ' ').validate(), hasLength(1));
    });
    test('out-of-range coordinates are rejected', () {
      expect(const ComplaintLocationCorrectionDraft(latitude: 91,
        longitude: -181, reason: 'Correction').validate(), hasLength(2));
    });
    test('non-finite coordinates are rejected', () {
      expect(const ComplaintLocationCorrectionDraft(latitude: double.nan,
        longitude: double.infinity, reason: 'Correction').validate(), hasLength(2));
    });
  });
}
