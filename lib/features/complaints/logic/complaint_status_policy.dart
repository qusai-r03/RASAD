/// Provisional Week 4 transition policy. Pure validation, not authorization.
/// Review and resolution are independent. The trusted backend must check
/// the authenticated employee, current stored values and audit atomically.
enum ComplaintReviewState { awaitingReview, approved, rejected }

enum ComplaintResolutionState { pending, inProgress, resolved }

class ComplaintStatusPolicy {
  static ComplaintReviewState parseReview(String? value) {
    switch (value?.trim().toLowerCase()) {
      case null:
      case 'pending':
      case 'awaiting_review':
        return ComplaintReviewState.awaitingReview;
      case 'approved':
        return ComplaintReviewState.approved;
      case 'rejected':
        return ComplaintReviewState.rejected;
      default:
        throw ArgumentError('Unknown review status.');
    }
  }

  static ComplaintResolutionState parseResolution(String value) {
    switch (value.trim().toLowerCase().replaceAll(' ', '_')) {
      case 'pending':
        return ComplaintResolutionState.pending;
      case 'in_progress':
        return ComplaintResolutionState.inProgress;
      case 'resolved':
        return ComplaintResolutionState.resolved;
      default:
        throw ArgumentError('Unknown complaint status.');
    }
  }

  static String resolutionValue(ComplaintResolutionState state) {
    switch (state) {
      case ComplaintResolutionState.pending:
        return 'pending';
      case ComplaintResolutionState.inProgress:
        return 'in_progress';
      case ComplaintResolutionState.resolved:
        return 'resolved';
    }
  }

  /// A new review decision does not modify resolution status.
  static bool canReview({
    required ComplaintReviewState current,
    required ComplaintResolutionState resolution,
    required ComplaintReviewState target,
  }) =>
      current == ComplaintReviewState.awaitingReview &&
      resolution == ComplaintResolutionState.pending &&
      (target == ComplaintReviewState.approved ||
          target == ComplaintReviewState.rejected);

  /// Normal progress only. Reopening requires a separate correction operation.
  static bool canChangeResolution({
    required ComplaintReviewState review,
    required ComplaintResolutionState current,
    required ComplaintResolutionState target,
  }) =>
      review == ComplaintReviewState.approved &&
      ((current == ComplaintResolutionState.pending &&
          target == ComplaintResolutionState.inProgress) ||
       (current == ComplaintResolutionState.inProgress &&
          target == ComplaintResolutionState.resolved));

  /// This is only the status precondition for reopening. The correction
  /// operation must also verify the real pending incorrect-status request,
  /// its linked report, acceptance, and explicit reopening instruction.
  static bool canReopen({
    required ComplaintReviewState review,
    required ComplaintResolutionState current,
  }) =>
      review == ComplaintReviewState.approved &&
      current == ComplaintResolutionState.resolved;
}
