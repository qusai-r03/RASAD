import 'package:cloud_firestore/cloud_firestore.dart';

import 'report_categories.dart';

class ReportModel {
  final String reportId;
  final String citizenId;
  // Legacy data only. Never use as a fallback for city authorization.
  final String? municipalityId;
  final String? cityId;
  final String? cityName;
  final String? areaId;
  final String? areaName;

  // Existing report category.
  final String category;

  // Preserve the three independent sources of classification.
  final String? aiPredictedCategory;
  // Server-provided confidence; absent on legacy or manual reports.
  final double? aiConfidence;
  final String? citizenSelectedCategory;
  final String? officialCategory;

  // Employee review status.
  final String? reviewStatus;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? rejectionReason;

  final String description;
  final String status;
  final String priority;
  final double latitude;
  final double longitude;
  final double? officialLatitude;
  final double? officialLongitude;
  final String? officialAreaId;
  final String? officialAreaName;
  final DateTime createdAt;
  final DateTime? workStartedAt;
  final DateTime? resolvedAt;
  final DateTime? citizenConfirmedAt;
  final String? imageUrl;

  const ReportModel({
    required this.reportId,
    required this.citizenId,
    this.municipalityId,
    this.cityId,
    this.cityName,
    this.areaId,
    this.areaName,
    required this.category,
    this.aiPredictedCategory,
    this.aiConfidence,
    this.citizenSelectedCategory,
    this.officialCategory,
    this.reviewStatus,
    this.reviewedBy,
    this.reviewedAt,
    this.rejectionReason,
    required this.description,
    required this.status,
    required this.priority,
    required this.latitude,
    required this.longitude,
    this.officialLatitude,
    this.officialLongitude,
    this.officialAreaId,
    this.officialAreaName,
    required this.createdAt,
    this.workStartedAt,
    this.resolvedAt,
    this.citizenConfirmedAt,
    this.imageUrl,
  });

  /// Both coordinates must be valid before treating a correction as applied.
  bool get hasOfficialLocation =>
      _validCoordinate(officialLatitude, 90) &&
      _validCoordinate(officialLongitude, 180);

  static bool _validCoordinate(double? value, double limit) =>
      value != null && value.isFinite && value.abs() <= limit;

  static double? _readCoordinate(Object? value, double limit) {
    if (value is! num) return null;
    final coordinate = value.toDouble();
    return _validCoordinate(coordinate, limit) ? coordinate : null;
  }

  /// Historical reports can predate the review workflow.
  /// This affects display only and never grants authorization.
  bool get hasLegacyOperationalStatus =>
      reviewStatus == null &&
      (normalizedStatus == 'resolved' || normalizedStatus == 'in_progress');

  /// Only pending complaints can enter the review workflow.
  bool get isAwaitingReview =>
      status == 'pending' &&
      (reviewStatus == null ||
          reviewStatus == 'pending' ||
          reviewStatus == 'awaiting_review') &&
      reviewedAt == null &&
      reviewedBy == null;

  /// Preserve recorded operational states without fabricating approval.
  String get effectiveDisplayStatus {
    if (reviewStatus == 'rejected') return 'rejected';

    if (hasLegacyOperationalStatus) return normalizedStatus;

    if (isAwaitingReview) return 'awaiting_review';

    if (reviewStatus == 'approved') return normalizedStatus;

    return 'unknown';
  }

  /// Display fallback only. The original stored fields remain unchanged.
  /// Official category for approved-category statistics only.
  /// Only approved reports with a recognized official key count, including historical keys.
  /// This does not filter operational counters or grant access to a report.
  String? get approvedStatisticsCategory {
    if (reviewStatus != 'approved') return null;
    return ReportCategories.readable.contains(officialCategory)
        ? officialCategory
        : null;
  }

  String get displayCategory =>
      ReportCategories.readable.contains(officialCategory)
      ? officialCategory!
      : citizenSelectedCategory ?? category;

  /// A verified correction replaces the entire location, even if its
  /// new area is unassigned. Never borrow the old area's ID or name.
  String? get effectiveAreaId =>
      _readIdentifier(hasOfficialLocation ? officialAreaId : areaId);

  String? get effectiveAreaName => effectiveAreaId == null
      ? null
      : _readOptionalString(hasOfficialLocation ? officialAreaName : areaName);

  // Display and aggregate legacy spellings only. Authorization and public
  // visibility still require an exact approved review status.
  static String statusKey(String? value) =>
      (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

  String get normalizedStatus => status.trim().toLowerCase().replaceAll(
    RegExp(r'[\s_-]+'), '_',
  );

  // Legacy serialization retained for compatibility. Not an update payload.
  // Use explicit authorized operations for geographic, review and history writes.
  Map<String, dynamic> toFirestore() {
    return {
      'reportId': reportId,
      'citizenId': citizenId,
      'municipalityId': municipalityId,
      'category': category,
      'description': description,
      'status': status,
      'priority': priority,
      'latitude': latitude,
      'longitude': longitude,
      'createdAt': Timestamp.fromDate(createdAt),
      'imageUrl': imageUrl,
    };
  }

  /// Complete data snapshot for transport/export, not a client write operation.
  Map<String, dynamic> toSnapshotMap() => {
    ...toFirestore(),
    'cityId': cityId,
    'cityName': cityName,
    'areaId': areaId,
    'areaName': areaName,
    'officialLatitude': officialLatitude,
    'officialLongitude': officialLongitude,
    'officialAreaId': officialAreaId,
    'officialAreaName': officialAreaName,
    'aiPredictedCategory': aiPredictedCategory,
    'aiConfidence': aiConfidence,
    'citizenSelectedCategory': citizenSelectedCategory,
    'officialCategory': officialCategory,
    'reviewStatus': reviewStatus,
    'reviewedBy': reviewedBy,
    'reviewedAt': reviewedAt == null ? null : Timestamp.fromDate(reviewedAt!),
    'rejectionReason': rejectionReason,
    'workStartedAt': workStartedAt == null
        ? null
        : Timestamp.fromDate(workStartedAt!),
    'resolvedAt': resolvedAt == null ? null : Timestamp.fromDate(resolvedAt!),
    'citizenConfirmedAt': citizenConfirmedAt == null
        ? null
        : Timestamp.fromDate(citizenConfirmedAt!),
  };

  // Reject malformed identifiers rather than normalize them into valid IDs.
  static String? _readIdentifier(dynamic value) {
    if (value is! String || value.isEmpty || value.trim() != value) {
      return null;
    }
    return value;
  }

  static DateTime? _readOptionalTimestamp(dynamic value) =>
      value is Timestamp ? value.toDate() : null;

  // Confidence is a numeric model score in [0, 1], never a default value.
  static double? _readAiConfidence(Object? value) {
    if (value is! num) return null;
    final confidence = value.toDouble();
    return confidence.isFinite && confidence >= 0 && confidence <= 1
        ? confidence
        : null;
  }

  // Safely read optional string values.
  static String? _readOptionalString(dynamic value) {
    if (value is! String) {
      return null;
    }

    final trimmedValue = value.trim();

    return trimmedValue.isEmpty ? null : trimmedValue;
  }

  // Convert a real Firestore document into ReportModel.
  factory ReportModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();

    if (data == null) {
      throw StateError('Report document does not exist.');
    }

    return ReportModel.fromMap(data, document.id);
  }

  // Convert raw report data into ReportModel.
  // This also allows unit testing without mocking DocumentSnapshot.
  factory ReportModel.fromMap(Map<String, dynamic> data, String documentId) {
    return ReportModel(
      reportId: data['reportId'] as String? ?? documentId,

      citizenId: data['citizenId'] as String,

      municipalityId: _readIdentifier(data['municipalityId']),
      cityId: _readIdentifier(data['cityId']),
      cityName: _readOptionalString(data['cityName']),
      areaId: _readIdentifier(data['areaId']),
      areaName: _readOptionalString(data['areaName']),

      // Existing report category.
      category: data['category'] is String ? data['category'] as String : '',

      // Independent classification fields.
      aiPredictedCategory: _readOptionalString(data['aiPredictedCategory']),
      aiConfidence: _readAiConfidence(data['aiConfidence']),

      citizenSelectedCategory: _readOptionalString(
        data['citizenSelectedCategory'],
      ),

      officialCategory: _readOptionalString(data['officialCategory']),

      // Employee review decision.
      reviewStatus: _readOptionalString(data['reviewStatus']),
      reviewedBy: _readIdentifier(data['reviewedBy']),
      reviewedAt: _readOptionalTimestamp(data['reviewedAt']),
      rejectionReason: _readOptionalString(data['rejectionReason']),

      description: data['description'] as String,

      status: data['status'] as String,

      priority: data['priority'] as String,

      latitude: (data['latitude'] as num).toDouble(),

      longitude: (data['longitude'] as num).toDouble(),
      officialLatitude: _readCoordinate(data['officialLatitude'], 90),
      officialLongitude: _readCoordinate(data['officialLongitude'], 180),
      officialAreaId: _readIdentifier(data['officialAreaId']),
      officialAreaName: _readOptionalString(data['officialAreaName']),

      createdAt: (data['createdAt'] as Timestamp).toDate(),
      workStartedAt: _readOptionalTimestamp(data['workStartedAt']),
      resolvedAt: _readOptionalTimestamp(data['resolvedAt']),
      citizenConfirmedAt: _readOptionalTimestamp(data['citizenConfirmedAt']),

      imageUrl: data['imageUrl'] as String?,
    );
  }
}
