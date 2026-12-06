import 'complaint_status_policy.dart';

/// Pure Week 4 correction review logic. This does not authorize or persist
/// changes. The trusted backend must re-read both records and validate them
/// atomically with the audit entry before committing a decision.
enum CorrectionReason {
  incorrectCategory,
  incorrectStatus,
  incorrectLocation,
  other,
}

enum CorrectionDecision { accepted, rejected }

class CorrectionReviewDraft {
  final String requestId;
  final String reportId;
  final CorrectionReason reasonType;
  final CorrectionDecision decision;
  final String? decisionReason;
  final bool reopenResolved;

  const CorrectionReviewDraft({
    required this.requestId,
    required this.reportId,
    required this.reasonType,
    required this.decision,
    this.decisionReason,
    this.reopenResolved = false,
  });
}

/// Result is a proposal, not a saved complaint or a history record.
class CorrectionReviewOutcome {
  final CorrectionDecision decision;
  final String? decisionReason;
  final String complaintStatus;
  final bool reopened;

  const CorrectionReviewOutcome({
    required this.decision,
    required this.decisionReason,
    required this.complaintStatus,
    required this.reopened,
  });
}

class CorrectionReviewLogic {
  static bool _canReopen(String reviewStatus, ComplaintResolutionState resolution) {
    try {
      return ComplaintStatusPolicy.canReopen(
        review: ComplaintStatusPolicy.parseReview(reviewStatus),
        current: resolution,
      );
    } on ArgumentError {
      return false;
    }
  }

  static CorrectionReviewOutcome evaluate({
    required CorrectionReviewDraft draft,
    required String currentRequestStatus,
    required String linkedReportId,
    required String complaintReviewStatus,
    required String complaintStatus,
  }) {
    if (draft.requestId.trim().isEmpty ||
        draft.reportId.trim().isEmpty ||
        draft.reportId != linkedReportId) {
      throw ArgumentError('Correction request must reference the linked report.');
    }
    if (currentRequestStatus != 'pending') {
      throw StateError('Correction request is not awaiting a decision.');
    }

    final ComplaintResolutionState resolution;
    try {
      resolution = ComplaintStatusPolicy.parseResolution(complaintStatus);
    } on ArgumentError {
      throw StateError('Unknown complaint status.');
    }
    final reason = draft.decisionReason?.trim();
    if (draft.decision == CorrectionDecision.rejected &&
        (reason == null || reason.isEmpty)) {
      throw ArgumentError('A rejection reason is required.');
    }

    if (draft.reopenResolved &&
        (draft.decision != CorrectionDecision.accepted ||
         draft.reasonType != CorrectionReason.incorrectStatus ||
         !_canReopen(complaintReviewStatus, resolution))) {
      throw StateError('Only an accepted incorrect-status request for an approved resolved complaint can reopen it.');
    }

    return CorrectionReviewOutcome(
      decision: draft.decision,
      decisionReason: reason == null || reason.isEmpty ? null : reason,
      // Provisional transition: reopen to in_progress. The team must approve
      // the stored status vocabulary and transition before backend integration.
      complaintStatus: draft.reopenResolved
          ? ComplaintStatusPolicy.resolutionValue(ComplaintResolutionState.inProgress)
          : complaintStatus,
      reopened: draft.reopenResolved,
    );
  }
}
