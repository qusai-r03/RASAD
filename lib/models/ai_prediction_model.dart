class AiPredictionModel {
  static const Set<String> allowedCategories = {
    'pothole',
    'garbage',
    'damaged_sidewalk',
    'stray_dogs',
  };

  static const Set<String> allowedPriorities = {'low', 'medium', 'high'};

  static const double minimumConfidence = 0.70;

  final String? aiPredictedCategory;
  final double aiConfidence;
  final String severity;
  final String? suggestedPriority;
  final bool requiresManualSelection;

  final String predictionId;
  final int predictionExpiresIn;
  final DateTime expiresAt;

  const AiPredictionModel._({
    required this.aiPredictedCategory,
    required this.aiConfidence,
    required this.severity,
    required this.suggestedPriority,
    required this.requiresManualSelection,
    required this.predictionId,
    required this.predictionExpiresIn,
    required this.expiresAt,
  });

  factory AiPredictionModel.fromJson(
    Map<String, dynamic> json, {
    required DateTime requestStartedAt,
  }) {
    if (json['success'] != true) {
      throw const FormatException('AI prediction was unsuccessful.');
    }

    final category = json['aiPredictedCategory'];
    final confidence = json['aiConfidence'];
    final severity = json['severity'];
    final priority = json['suggestedPriority'];
    final manualSelection = json['requiresManualSelection'];
    final predictionId = json['predictionId'];
    final expiresIn = json['predictionExpiresIn'];

    if (category != null &&
        (category is! String || !allowedCategories.contains(category))) {
      throw const FormatException('Invalid AI category.');
    }

    if (confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1) {
      throw const FormatException('Invalid AI confidence.');
    }

    if (severity is! String ||
        (!allowedPriorities.contains(severity) && severity != 'unknown')) {
      throw const FormatException('Invalid AI severity.');
    }

    if (priority != null &&
        (priority is! String || !allowedPriorities.contains(priority))) {
      throw const FormatException('Invalid suggested priority.');
    }

    if (manualSelection is! bool) {
      throw const FormatException('Invalid manual selection indicator.');
    }

    if (predictionId is! String ||
        predictionId.isEmpty ||
        predictionId.trim() != predictionId) {
      throw const FormatException('Invalid prediction reference.');
    }

    if (expiresIn is! int || expiresIn <= 0 || expiresIn > 600) {
      throw const FormatException('Invalid prediction expiration.');
    }

    final mustSelectManually =
        category == null || confidence < minimumConfidence;

    if (mustSelectManually && !manualSelection) {
      throw const FormatException('Inconsistent manual selection state.');
    }

    if (priority != null &&
        (manualSelection || severity == 'unknown' || priority != severity)) {
      throw const FormatException('Inconsistent suggested priority.');
    }

    return AiPredictionModel._(
      aiPredictedCategory: category as String?,
      aiConfidence: confidence.toDouble(),
      severity: severity,
      suggestedPriority: priority as String?,
      requiresManualSelection: manualSelection || mustSelectManually,
      predictionId: predictionId,
      predictionExpiresIn: expiresIn,
      expiresAt: requestStartedAt.toUtc().add(Duration(seconds: expiresIn)),
    );
  }

  double get confidencePercentage => aiConfidence * 100;

  bool get isLowConfidence => aiConfidence < minimumConfidence;

  bool get isUnknownCategory => aiPredictedCategory == null;

  bool get isExpired => isExpiredAt(DateTime.now());

  bool isExpiredAt(DateTime time) {
    return !time.toUtc().isBefore(expiresAt);
  }

  bool get hasSuggestedPriority => suggestedPriority != null;

  static String categoryLabel(String? category) {
    switch (category) {
      case 'pothole':
        return 'حفر الطرق';

      case 'garbage':
        return 'النفايات';

      case 'damaged_sidewalk':
        return 'الأرصفة المتضررة';

      case 'stray_dogs':
        return 'الكلاب الضالة';

      default:
        return 'تصنيف غير معروف';
    }
  }

  static String priorityLabel(String? priority) {
    switch (priority) {
      case 'low':
        return 'منخفضة';

      case 'medium':
        return 'متوسطة';

      case 'high':
        return 'مرتفعة';

      default:
        return 'غير محددة';
    }
  }
}
