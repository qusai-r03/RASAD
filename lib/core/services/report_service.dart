import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/report_model.dart';
import '../config/city_runtime.dart';
import 'employee_operations_api_service.dart';
import '../../models/employee_city_assignment.dart';

class EmployeeNote {
  final String text;
  final String employeeId;
  final DateTime? createdAt;

  const EmployeeNote({
    required this.text,
    required this.employeeId,
    required this.createdAt,
  });
}

class ReportService {
  final FirebaseFirestore _firestore;

  EmployeeOperationsApiService get _employeeApi =>
      EmployeeOperationsApiService(app: _firestore.app);

  ReportService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  // Proposed official categories.
  static const Set<String> allowedCategories = {
    'pothole',
    'garbage',
    'street_light',
    'water_leak',
    'damaged_sidewalk',
    'stray_dogs',
  };

  // Allowed employee review decisions.
  static const Set<String> allowedReviewDecisions = {'approved', 'rejected'};

  static const Set<String> allowedPriorities = {'low', 'medium', 'high'};

  CollectionReference<Map<String, dynamic>> get _reportsCollection =>
      _firestore.collection('reports');

  // Get a report by its ID.
  Future<ReportModel?> getReportById(String reportId) async {
    final document = await _reportsCollection.doc(reportId).get();

    if (!document.exists) {
      return null;
    }

    return ReportModel.fromFirestore(document);
  }

  // Get reports belonging to a citizen.
  Future<List<ReportModel>> getCitizenReports(String citizenId) async {
    final snapshot = await _reportsCollection
        .where('citizenId', isEqualTo: citizenId)
        .get();

    return snapshot.docs
        .map((document) => ReportModel.fromFirestore(document))
        .toList();
  }

  /// City query for the new architecture. Requires matching deployed rules.
  /// Never falls back to municipalityId or filters an unrestricted collection.
  Future<List<ReportModel>> getEmployeeReports(String cityId) async {
    final id = EmployeeCityAssignment.requireCityId(cityId);
    final snapshot = await _reportsCollection
        .where('cityId', isEqualTo: id)
        .get();
    return snapshot.docs.map(ReportModel.fromFirestore).toList();
  }

  /// Read the employee city assignment in a single profile read.
  Future<EmployeeCityAssignment> getEmployeeCityAssignment(
    String employeeUid,
  ) async {
    if (employeeUid.trim().isEmpty) {
      throw ArgumentError('Employee UID cannot be empty.');
    }
    final document = await _firestore
        .collection('employees')
        .doc(employeeUid)
        .get();
    final data = document.data();
    if (data == null) {
      throw StateError('Employee profile not found.');
    }
    return EmployeeCityAssignment.fromMap(data);
  }

  Future<String> getEmployeeCityId(String employeeUid) async =>
      (await getEmployeeCityAssignment(employeeUid)).cityId;

  Future<String> getEmployeeCityName(String employeeUid) async =>
      (await getEmployeeCityAssignment(employeeUid)).cityName;

  // Temporary legacy query for existing screens only, until coordinated cutover.
  Future<List<ReportModel>> getLegacyMunicipalityReports(
    String municipalityId,
  ) async {
    final snapshot = await _reportsCollection
        .where('municipalityId', isEqualTo: municipalityId)
        .get();

    return snapshot.docs
        .map((document) => ReportModel.fromFirestore(document))
        .toList();
  }

  // Get the municipality assigned to an employee.
  Future<String> getEmployeeMunicipalityId(String employeeUid) async {
    final document = await _firestore
        .collection('employees')
        .doc(employeeUid)
        .get();

    if (!document.exists) {
      throw StateError('Employee profile not found.');
    }

    final municipalityId = document.data()?['municipalityId'];

    if (municipalityId is! String || municipalityId.trim().isEmpty) {
      throw StateError('Employee municipality is missing.');
    }

    return municipalityId;
  }

  static const bool _atomicEditsRequested = CityRuntime.edits;

  // Update report priority.
  Future<void> updateReportPriority({
    required String reportId,
    required String priority,
  }) async {
    if (!allowedPriorities.contains(priority)) {
      throw ArgumentError('Invalid report priority.');
    }

    if (employeeOperationsApiEnabled) {
      _operationReport(reportId);
      await _employeeApi.execute(
        reportId: reportId,
        operation: ['priority'],
        method: 'PATCH',
        body: {'priority': priority},
      );
      return;
    }

    if (_atomicEditsRequested) {
      await _atomicEdit(reportId, 'priority_changed', {'priority': priority});
      return;
    }
    await _reportsCollection.doc(reportId).update({'priority': priority});
  }

  // Update the official report category.
  Future<void> updateOfficialCategory({
    required String reportId,
    required String officialCategory,
  }) async {
    if (reportId.trim().isEmpty) {
      throw ArgumentError('Report ID cannot be empty.');
    }

    if (!allowedCategories.contains(officialCategory)) {
      throw ArgumentError('Invalid official category.');
    }

    if (employeeOperationsApiEnabled) {
      _operationReport(reportId);
      await _employeeApi.execute(
        reportId: reportId,
        operation: ['category'],
        method: 'PATCH',
        body: {'officialCategory': officialCategory},
      );
      return;
    }

    if (_atomicEditsRequested) {
      await _atomicEdit(reportId, 'category_corrected', {
        'officialCategory': officialCategory,
      });
      return;
    }
    await _reportsCollection.doc(reportId).update({
      'officialCategory': officialCategory,
    });
  }

  // Update the employee's review decision.
  Future<void> updateReviewStatus({
    required String reportId,
    required String reviewStatus,
  }) async {
    if (reportId.trim().isEmpty) {
      throw ArgumentError('Report ID cannot be empty.');
    }

    if (!allowedReviewDecisions.contains(reviewStatus)) {
      throw ArgumentError('Invalid review decision.');
    }

    if (CityRuntime.city) {
      throw StateError('City review requires the audited review operation.');
    }
    await _reportsCollection.doc(reportId).update({
      'reviewStatus': reviewStatus,
    });
  }

  // Preview-only operations. The server rules validate identity, city, state,
  // protected fields and timestamps; this flag is not an authorization boundary.
  void _requireCityOperationsPreview() {
    if (!CityRuntime.allowsProject(_firestore.app.options.projectId)) {
      throw StateError('City operations are not enabled for this project.');
    }
  }

  DocumentReference<Map<String, dynamic>> _operationReport(String reportId) {
    _requireCityOperationsPreview();
    if (reportId.trim().isEmpty ||
        reportId.trim() != reportId ||
        reportId.contains('/')) {
      throw ArgumentError('Invalid report ID.');
    }
    return _reportsCollection.doc(reportId);
  }

  Future<void> updateComplaintStatus({
    required String reportId,
    required String status,
  }) async {
    final report = _operationReport(reportId);
    final timestampField = switch (status) {
      'in_progress' => 'workStartedAt',
      'resolved' => 'resolvedAt',
      _ => throw ArgumentError('Invalid complaint status.'),
    };
    final changes = <String, dynamic>{
      'status': status,
      timestampField: FieldValue.serverTimestamp(),
    };
    if (employeeOperationsApiEnabled) {
      await _employeeApi.execute(
        reportId: reportId,
        operation: ['status'],
        method: 'PATCH',
        body: {'status': status},
      );
      return;
    }

    if (_atomicEditsRequested) {
      await _atomicEdit(reportId, 'resolution_changed', changes);
      return;
    }
    await report.update(changes);
  }

  Future<void> confirmComplaintResolution({required String reportId}) async {
    final report = _operationReport(reportId);
    final changes = <String, dynamic>{
      'citizenConfirmedAt': FieldValue.serverTimestamp(),
    };
    if (_atomicEditsRequested) {
      await _atomicEdit(reportId, 'citizen_confirmed', changes);
      return;
    }
    await report.update(changes);
  }

  Future<void> addEmployeeNote({
    required String reportId,
    required String text,
  }) async {
    final report = _operationReport(reportId);
    final note = text.trim();
    if (note.isEmpty || note.runes.length > 500) {
      throw ArgumentError('The note must contain 1 to 500 characters.');
    }
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Employee is not signed in.');
    await report.collection('employeeNotes').add({
      'text': note,
      'employeeId': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // Internal audit reads use the same city-scoped rules as employee notes.
  // Correction audits live in separate request subcollections.
  Future<List<Map<String, dynamic>>> loadReportAuditHistory(
    String reportId,
  ) async {
    final report = _operationReport(reportId);
    final events = <Map<String, dynamic>>[];
    final ordinary = await report.collection('auditHistory').get();
    for (final event in ordinary.docs) {
      events.add(event.data());
    }
    final requests = await report.collection('correctionRequests').get();
    for (final request in requests.docs) {
      if (!['accepted', 'rejected'].contains(request.data()['status'])) {
        continue;
      }
      final decision = await request.reference
          .collection('audit')
          .doc('decision')
          .get();
      final data = decision.data();
      if (data != null) events.add(data);
    }
    return events;
  }

  Stream<List<EmployeeNote>> watchEmployeeNotes(String reportId) {
    return _operationReport(reportId)
        .collection('employeeNotes')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs.map((document) {
            final data = document.data();
            final timestamp = data['createdAt'];
            return EmployeeNote(
              text: data['text'] as String,
              employeeId: data['employeeId'] as String,
              createdAt: timestamp is Timestamp ? timestamp.toDate() : null,
            );
          }).toList(),
        );
  }

  /// Emulator-only initial review. Rules require the matching immutable audit
  /// event in the same atomic transaction, and validate the stored city/state.
  Future<void> reviewComplaint({
    required String reportId,
    required String decision,
    String? officialCategory,
    String? priority,
    String? rejectionReason,
  }) async {
    final report = _operationReport(reportId);
    const reviewEnabled = CityRuntime.review;
    if (!reviewEnabled) throw StateError('Atomic review preview is disabled.');
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Employee is not signed in.');
    final reason = rejectionReason?.trim();
    if (decision == 'approved') {
      if (!allowedCategories.contains(officialCategory) ||
          !allowedPriorities.contains(priority) ||
          (reason != null && reason.isNotEmpty)) {
        throw ArgumentError('Approval requires a valid category and priority.');
      }
    } else if (decision == 'rejected') {
      if (reason == null ||
          reason.isEmpty ||
          reason.runes.length > 500 ||
          officialCategory != null ||
          priority != null) {
        throw ArgumentError(
          'Rejection requires a reason only (1–500 characters).',
        );
      }
    } else {
      throw ArgumentError('Invalid review decision.');
    }
    if (employeeOperationsApiEnabled) {
      await _employeeApi.execute(
        reportId: reportId,
        operation: ['review'],
        method: 'POST',
        body: {
          'decision': decision,
          'officialCategory': ?officialCategory,
          'priority': ?priority,
          if (reason != null && reason.isNotEmpty) 'rejectionReason': reason,
        },
      );
      return;
    }

    final audit = report.collection('auditHistory').doc('initial-review');
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(report);
      final before = snapshot.data();
      if (before == null ||
          ![
            null,
            'pending',
            'awaiting_review',
          ].contains(before['reviewStatus']) ||
          before['status'] != 'pending') {
        throw StateError('Report is not awaiting initial review.');
      }
      final changes = <String, dynamic>{
        'reviewStatus': decision,
        'reviewedBy': uid,
        'reviewedAt': FieldValue.serverTimestamp(),
        'rejectionReason': decision == 'rejected' ? reason : null,
        if (decision == 'approved') 'officialCategory': officialCategory,
        if (decision == 'approved') 'priority': priority,
      };
      transaction.update(report, changes);
      transaction.set(audit, {
        'reportId': report.id,
        'actorUid': uid,
        'action': decision == 'approved'
            ? 'complaint_approved'
            : 'complaint_rejected',
        'cityId': before['cityId'],
        'oldValues': {
          'reviewStatus': before['reviewStatus'],
          'officialCategory': before['officialCategory'],
          'priority': before['priority'],
        },
        'newValues': {
          'reviewStatus': decision,
          'officialCategory': decision == 'approved'
              ? officialCategory
              : before['officialCategory'],
          'priority': decision == 'approved' ? priority : before['priority'],
          'rejectionReason': decision == 'rejected' ? reason : null,
        },
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static const _auditedFields = [
    'priority',
    'officialCategory',
    'status',
    'workStartedAt',
    'resolvedAt',
    'citizenConfirmedAt',
  ];

  Future<void> _atomicEdit(
    String reportId,
    String action,
    Map<String, dynamic> changes,
  ) async {
    final report = _operationReport(reportId);
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Authentication required.');
    final audit = report.collection('auditHistory').doc();
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(report);
      final before = snapshot.data();
      if (before == null || before['reviewStatus'] != 'approved') {
        throw StateError('An approved report is required.');
      }
      final oldValues = <String, dynamic>{
        for (final field in _auditedFields) field: before[field],
      };
      final newValues = <String, dynamic>{...oldValues, ...changes};
      transaction.update(report, {...changes, 'lastAuditId': audit.id});
      transaction.set(audit, {
        'reportId': report.id,
        'actorUid': uid,
        'action': action,
        'cityId': before['cityId'],
        'oldValues': oldValues,
        'newValues': newValues,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Persists a proposal only. No official coordinate or routing change is
  /// authorized until trusted geographic validation and atomic application.
  Future<void> proposeLocationCorrection({
    required String reportId,
    required double latitude,
    required double longitude,
    required String reason,
  }) async {
    final report = _operationReport(reportId);
    const enabled = CityRuntime.location;
    if (!enabled) throw StateError('Location proposal preview is disabled.');
    final trimmed = reason.trim();
    if (!latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180 ||
        trimmed.isEmpty ||
        trimmed.runes.length > 500) {
      throw ArgumentError('Invalid coordinates or correction reason.');
    }
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Authentication required.');
    final proposal = report.collection('locationProposals').doc();
    await _firestore.runTransaction((transaction) async {
      final before = (await transaction.get(report)).data();
      if (before == null || before['reviewStatus'] != 'approved') {
        throw StateError('An approved report is required.');
      }
      final originalLatitude = before['latitude'];
      final originalLongitude = before['longitude'];
      if (latitude == originalLatitude && longitude == originalLongitude) {
        throw ArgumentError('Change at least one coordinate.');
      }
      transaction.set(proposal, {
        'reportId': report.id,
        'actorUid': uid,
        'cityId': before['cityId'],
        'originalLatitude': originalLatitude,
        'originalLongitude': originalLongitude,
        'proposedLatitude': latitude,
        'proposedLongitude': longitude,
        'reason': trimmed,
        'status': 'pending_geographic_validation',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Read-only proposal history; Firestore rules enforce same-city access.
  Stream<List<Map<String, dynamic>>> watchLocationProposals(String reportId) {
    final report = _operationReport(reportId);
    if (!CityRuntime.location) {
      throw StateError('Location proposals are disabled.');
    }
    return report
        .collection('locationProposals')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => {...doc.data(), 'proposalId': doc.id})
              .toList(),
        );
  }

  bool get trustedLocationEnabled =>
      employeeOperationsApiEnabled && CityRuntime.location;

  Future<Map<String, dynamic>> validateLocationCorrection({
    required String reportId,
    required String proposalId,
  }) async {
    _operationReport(reportId);
    if (!trustedLocationEnabled) {
      throw StateError('Trusted location operations are disabled.');
    }
    return _employeeApi.execute(
      reportId: reportId,
      operation: ['location-proposals', proposalId, 'validate'],
      method: 'POST',
    );
  }

  Future<void> applyLocationCorrection({
    required String reportId,
    required String proposalId,
  }) async {
    _operationReport(reportId);
    if (!trustedLocationEnabled) {
      throw StateError('Trusted location operations are disabled.');
    }
    final result = await _employeeApi.execute(
      reportId: reportId,
      operation: ['location-proposals', proposalId, 'apply'],
      method: 'POST',
    );
    if (result['applied'] != true || result['proposalId'] != proposalId) {
      throw StateError('Unable to confirm location application.');
    }
  }

  // Isolated correction contract; reason type is read from the stored request.
  Future<void> decideCorrectionRequest({
    required String reportId,
    required String requestId,
    required String decision,
    String? decisionReason,
    bool reopenResolved = false,
  }) async {
    final report = _operationReport(reportId);
    const enabled = CityRuntime.corrections;
    if (!enabled) throw StateError('Correction preview is disabled.');
    if (!RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(requestId)) {
      throw ArgumentError('Invalid request ID.');
    }
    final reason = decisionReason?.trim();
    if (!['accepted', 'rejected'].contains(decision) ||
        (decision == 'rejected' && (reason == null || reason.isEmpty)) ||
        (reason != null && reason.runes.length > 500)) {
      throw ArgumentError('Invalid decision or reason.');
    }
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Authentication required.');
    if (employeeOperationsApiEnabled) {
      await _employeeApi.execute(
        reportId: reportId,
        operation: ['correction-requests', requestId, 'decision'],
        method: 'POST',
        body: {
          'decision': decision,
          'decisionReason': reason == null || reason.isEmpty ? null : reason,
          'reopenResolved': reopenResolved,
        },
      );
      return;
    }

    final request = report.collection('correctionRequests').doc(requestId);
    final audit = request.collection('audit').doc('decision');
    await _firestore.runTransaction((tx) async {
      final parent = (await tx.get(report)).data();
      final before = (await tx.get(request)).data();
      if (parent == null ||
          before == null ||
          before['status'] != 'pending' ||
          before['reportId'] != reportId ||
          before['citizenId'] != parent['citizenId']) {
        throw StateError('Correction request is unavailable.');
      }
      if (reopenResolved &&
          (decision != 'accepted' ||
              before['reasonType'] != 'incorrect_status' ||
              parent['reviewStatus'] != 'approved' ||
              parent['status'] != 'resolved')) {
        throw StateError('Complaint is not eligible for reopening.');
      }
      final note = reason == null || reason.isEmpty ? null : reason;
      final oldValues = <String, dynamic>{
        'requestStatus': before['status'],
        'complaintStatus': parent['status'],
        'resolvedAt': parent['resolvedAt'],
        'citizenConfirmedAt': parent['citizenConfirmedAt'],
      };
      tx.update(request, {
        'status': decision,
        'decisionReason': note,
        'decidedBy': uid,
        'decidedAt': FieldValue.serverTimestamp(),
        'reopened': reopenResolved,
      });
      if (reopenResolved) {
        tx.update(report, {
          'status': 'in_progress',
          'resolvedAt': null,
          'citizenConfirmedAt': null,
          'lastCorrectionRequestId': requestId,
        });
      }
      tx.set(audit, {
        'reportId': reportId,
        'requestId': requestId,
        'actorUid': uid,
        'cityId': parent['cityId'],
        'action': decision == 'accepted'
            ? 'correction_accepted'
            : 'correction_rejected',
        'oldValues': oldValues,
        'newValues': {
          'requestStatus': decision,
          'complaintStatus': reopenResolved ? 'in_progress' : parent['status'],
          'resolvedAt': reopenResolved ? null : parent['resolvedAt'],
          'citizenConfirmedAt': reopenResolved
              ? null
              : parent['citizenConfirmedAt'],
          'reopened': reopenResolved,
          'decisionReason': note,
        },
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  DocumentReference<Map<String, dynamic>> _correctionReport(String reportId) {
    final report = _operationReport(reportId);
    const enabled = CityRuntime.corrections;
    if (!enabled) throw StateError('Correction preview is disabled.');
    return report;
  }

  Future<void> submitCorrectionRequest({
    required String reportId,
    required String reasonType,
    required String reason,
  }) async {
    final report = _correctionReport(reportId);
    final text = reason.trim();
    if (![
          'incorrect_category',
          'incorrect_status',
          'incorrect_location',
          'other',
        ].contains(reasonType) ||
        text.isEmpty ||
        text.runes.length > 500) {
      throw ArgumentError('Invalid correction request.');
    }
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Authentication required.');
    await report.collection('correctionRequests').add({
      'reportId': report.id,
      'citizenId': uid,
      'reasonType': reasonType,
      'reason': text,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  watchCorrectionRequests(String reportId) =>
      _correctionReport(reportId)
          .collection('correctionRequests')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((s) => s.docs);
}
