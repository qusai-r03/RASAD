/// Week 4 client-side validation only; trusted backend must repeat all checks.
/// Does not write to Firestore or grant employee permissions.
class ComplaintReviewDraft {
  static const categories = {'pothole', 'garbage', 'street_light', 'water_leak', 'damaged_sidewalk', 'stray_dogs'};
  static const priorities = {'low', 'medium', 'high'};

  final String decision;
  final String? officialCategory;
  final String? priority;
  final String? rejectionReason;

  const ComplaintReviewDraft({
    required this.decision,
    this.officialCategory,
    this.priority,
    this.rejectionReason,
  });

  /// Returns validation errors without changing the original report.
  List<String> validate() {
    final errors = <String>[];
    if (decision == 'approved') {
      if (!categories.contains(officialCategory)) {
        errors.add('Select a valid official category.');
      }
      if (!priorities.contains(priority)) {
        errors.add('Select a valid priority.');
      }
      if (rejectionReason?.trim().isNotEmpty ?? false) {
        errors.add('An approved report cannot have a rejection reason.');
      }
    } else if (decision == 'rejected') {
      if (rejectionReason == null || rejectionReason!.trim().isEmpty) {
        errors.add('Enter a rejection reason.');
      }
    } else {
      errors.add('Select approve or reject.');
    }
    return errors;
  }
}

/// A proposed correction, distinct from the citizen's original GPS location.
class ComplaintLocationCorrectionDraft {
  final double latitude;
  final double longitude;
  final String reason;

  const ComplaintLocationCorrectionDraft({
    required this.latitude,
    required this.longitude,
    required this.reason,
  });

  List<String> validate() {
    final errors = <String>[];
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      errors.add('Invalid latitude.');
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      errors.add('Invalid longitude.');
    }
    if (reason.trim().isEmpty) {
      errors.add('Enter a location correction reason.');
    }
    return errors;
  }
}
