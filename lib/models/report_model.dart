import 'package:cloud_firestore/cloud_firestore.dart';

class ReportModel {
  final String reportId;
  final String citizenId;
  final String? cityId;
  final String category;
  final String description;
  final String status;
  final String? reviewStatus;
  final String priority;
  final double latitude;
  final double longitude;
  final DateTime createdAt;
  final DateTime? workStartedAt;
  final DateTime? resolvedAt;
  final DateTime? citizenConfirmedAt;
  final String? imageUrl;

  const ReportModel({
    required this.reportId,
    required this.citizenId,
    String? cityId,
    String? municipalityId,
    required this.category,
    required this.description,
    required this.status,
    this.reviewStatus,
    required this.priority,
    required this.latitude,
    required this.longitude,
    required this.createdAt,
    this.workStartedAt,
    this.resolvedAt,
    this.citizenConfirmedAt,
    this.imageUrl,
  }) : cityId = cityId ?? municipalityId;

  String? get municipalityId => cityId;

  Map<String, dynamic> toFirestore() {
    final startedAt = workStartedAt;
    final completedAt = resolvedAt;
    final confirmedAt = citizenConfirmedAt;
    final review = reviewStatus;

    return {
      'reportId': reportId,
      'citizenId': citizenId,
      'cityId': cityId,
      'category': category,
      'description': description,
      'status': status,
      'reviewStatus': ?review,
      'priority': priority,
      'latitude': latitude,
      'longitude': longitude,
      'createdAt': Timestamp.fromDate(createdAt),
      if (startedAt != null)
        'workStartedAt': Timestamp.fromDate(startedAt),
      if (completedAt != null)
        'resolvedAt': Timestamp.fromDate(completedAt),
      if (confirmedAt != null)
        'citizenConfirmedAt': Timestamp.fromDate(confirmedAt),
      'imageUrl': imageUrl,
    };
  }

  factory ReportModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();

    if (data == null) {
      throw StateError('Report document does not exist.');
    }

    return ReportModel(
      reportId: data['reportId'] as String? ?? document.id,
      citizenId: data['citizenId'] as String,
      cityId:
          data['cityId'] as String? ?? data['municipalityId'] as String?,
      category: data['category'] as String,
      description: data['description'] as String,
      status: data['status'] as String,
      reviewStatus: data['reviewStatus'] as String?,
      priority: data['priority'] as String,
      latitude: (data['latitude'] as num).toDouble(),
      longitude: (data['longitude'] as num).toDouble(),
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      workStartedAt: (data['workStartedAt'] as Timestamp?)?.toDate(),
      resolvedAt: (data['resolvedAt'] as Timestamp?)?.toDate(),
      citizenConfirmedAt: (data['citizenConfirmedAt'] as Timestamp?)?.toDate(),
      imageUrl: data['imageUrl'] as String?,
    );
  }
}