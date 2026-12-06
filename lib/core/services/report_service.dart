import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/report_model.dart';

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
  static const week4Preview =
      bool.fromEnvironment('USE_FIREBASE_EMULATORS') &&
      bool.fromEnvironment('ENABLE_CORRECTION_DECISIONS_PREVIEW');

  final FirebaseFirestore _firestore;

  ReportService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _reportsCollection =>
      _firestore.collection('reports');

  CollectionReference<Map<String, dynamic>> _employeeNotes(String reportId) {
    return _reportsCollection.doc(reportId).collection('employeeNotes');
  }

  Future<ReportModel?> getReportById(String reportId) async {
    final document = await _reportsCollection.doc(reportId).get();

    if (!document.exists) {
      return null;
    }

    return ReportModel.fromFirestore(document);
  }

  Future<List<ReportModel>> getCitizenReports(String citizenId) async {
    final snapshot = await _reportsCollection
        .where('citizenId', isEqualTo: citizenId)
        .get();

    return snapshot.docs
        .map((document) => ReportModel.fromFirestore(document))
        .toList();
  }

  Future<List<ReportModel>> getEmployeeReports(String cityId) async {
    final snapshot = await _reportsCollection
        .where('cityId', isEqualTo: cityId)
        .get();

    return snapshot.docs
        .map((document) => ReportModel.fromFirestore(document))
        .toList();
  }

  Future<String> getEmployeeCityId(String employeeUid) async {
    final document = await _firestore
        .collection('employees')
        .doc(employeeUid)
        .get();

    if (!document.exists) {
      throw StateError('Employee profile not found.');
    }

    final cityId = document.data()?['cityId'];

    if (cityId is! String || cityId.trim().isEmpty) {
      throw StateError('Employee city is missing.');
    }

    return cityId;
  }

  DocumentReference<Map<String, dynamic>> _operationReport(String reportId) {
    _requireCityOperationsPreview();
    if (reportId.trim().isEmpty || reportId.trim() != reportId ||
        reportId.contains('/')) {
      throw ArgumentError('Invalid report ID.');
    }
    return _reportsCollection.doc(reportId);
  }

  Future<void> updateComplaintStatus({
    required String reportId,
    required String status,
  }) async {
    if (reportId.trim().isEmpty) {
      throw ArgumentError('Report ID cannot be empty.');
    }

    final timestampField = switch (status) {
      'in_progress' => 'workStartedAt',
      'resolved' => 'resolvedAt',
      _ => throw ArgumentError('Invalid complaint status.'),
    };

    final changes = <String, dynamic>{
      'status': status,
      timestampField: FieldValue.serverTimestamp(),
    };
    if (week4Preview) {
      await _atomicEdit(reportId, 'resolution_changed', changes);
      return;
    }
    await _reportsCollection.doc(reportId).update(changes);
  }

  Future<void> confirmComplaintResolution({
    required String reportId,
  }) async {
    if (reportId.trim().isEmpty) {
      throw ArgumentError('Report ID cannot be empty.');
    }

    final changes = <String, dynamic>{
      'citizenConfirmedAt': FieldValue.serverTimestamp(),
    };
    if (week4Preview) {
      await _atomicEdit(reportId, 'citizen_confirmed', changes);
      return;
    }
    await _reportsCollection.doc(reportId).update(changes);
  }

  Future<void> addEmployeeNote({
    required String reportId,
    required String text,
  }) async {
    if (reportId.trim().isEmpty) {
      throw ArgumentError('Report ID cannot be empty.');
    }

    final note = text.trim();
    if (note.isEmpty || note.runes.length > 500) {
      throw ArgumentError('The note must contain 1 to 500 characters.');
    }

    final employeeId = FirebaseAuth.instance.currentUser?.uid;
    if (employeeId == null) {
      throw StateError('Employee is not signed in.');
    }

    await _employeeNotes(reportId).add({
      'text': note,
      'employeeId': employeeId,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<EmployeeNote>> watchEmployeeNotes(String reportId) {
    return _employeeNotes(reportId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((document) {
            final data = document.data();

            return EmployeeNote(
              text: data['text'] as String,
              employeeId: data['employeeId'] as String,
              createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
            );
          }).toList();
        });
  }

  // Internal audit reads use the same city-scoped rules as employee notes.
  // Correction audits live in separate request subcollections.
  Future<List<Map<String, dynamic>>> loadReportAuditHistory(String reportId) async {
    final report = _operationReport(reportId);
    final events = <Map<String, dynamic>>[];
    final ordinary = await report.collection('auditHistory').get();
    for (final event in ordinary.docs) {
      events.add(event.data());
    }
    final requests = await report.collection('correctionRequests').get();
    for (final request in requests.docs) {
      if (!['accepted', 'rejected'].contains(request.data()['status'])) continue;
      final decision = await request.reference.collection('audit').doc('decision').get();
      final data = decision.data();
      if (data != null) events.add(data);
    }
    return events;
  }

  static const _auditedFields = [
    'priority', 'officialCategory', 'status', 'workStartedAt',
    'resolvedAt', 'citizenConfirmedAt',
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

  // Isolated correction contract; reason type is read from the stored request.
  Future<void> decideCorrectionRequest({
    required String reportId,
    required String requestId,
    required String decision,
    String? decisionReason,
    bool reopenResolved = false,
  }) async {
    final report = _operationReport(reportId);
    if (!week4Preview) throw StateError('Correction preview is disabled.');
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
    final request = report.collection('correctionRequests').doc(requestId);
    final audit = request.collection('audit').doc('decision');
    await _firestore.runTransaction((tx) async {
      final parent = (await tx.get(report)).data();
      final before = (await tx.get(request)).data();
      if (parent == null || before == null || before['status'] != 'pending' ||
          before['reportId'] != reportId || before['citizenId'] != parent['citizenId']) {
        throw StateError('Correction request is unavailable.');
      }
      if (reopenResolved && (decision != 'accepted' ||
          before['reasonType'] != 'incorrect_status' ||
          parent['reviewStatus'] != 'approved' || parent['status'] != 'resolved')) {
        throw StateError('Complaint is not eligible for reopening.');
      }
      final note = reason == null || reason.isEmpty ? null : reason;
      final oldValues = <String,dynamic>{
        'requestStatus': before['status'], 'complaintStatus': parent['status'],
        'resolvedAt': parent['resolvedAt'], 'citizenConfirmedAt': parent['citizenConfirmedAt'],
      };
      tx.update(request, {
        'status': decision, 'decisionReason': note, 'decidedBy': uid,
        'decidedAt': FieldValue.serverTimestamp(), 'reopened': reopenResolved,
      });
      if (reopenResolved) {
        tx.update(report, {
          'status': 'in_progress', 'resolvedAt': null, 'citizenConfirmedAt': null,
          'lastCorrectionRequestId': requestId,
        });
      }
      tx.set(audit, {
        'reportId': reportId, 'requestId': requestId, 'actorUid': uid,
        'cityId': parent['cityId'],
        'action': decision == 'accepted' ? 'correction_accepted' : 'correction_rejected',
        'oldValues': oldValues,
        'newValues': {
          'requestStatus': decision,
          'complaintStatus': reopenResolved ? 'in_progress' : parent['status'],
          'resolvedAt': reopenResolved ? null : parent['resolvedAt'],
          'citizenConfirmedAt': reopenResolved ? null : parent['citizenConfirmedAt'],
          'reopened': reopenResolved, 'decisionReason': note,
        },
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  DocumentReference<Map<String, dynamic>> _correctionReport(String reportId) {
    final report = _operationReport(reportId);
    if (!week4Preview) throw StateError('Correction preview is disabled.');
    return report;
  }

  Future<void> submitCorrectionRequest({
    required String reportId,
    required String reasonType,
    required String reason,
  }) async {
    final report = _correctionReport(reportId);
    final text = reason.trim();
    if (!['incorrect_category', 'incorrect_status', 'incorrect_location', 'other']
        .contains(reasonType) || text.isEmpty || text.runes.length > 500) {
      throw ArgumentError('Invalid correction request.');
    }
    final uid = FirebaseAuth.instanceFor(app: _firestore.app).currentUser?.uid;
    if (uid == null) throw StateError('Authentication required.');
    await report.collection('correctionRequests').add({
      'reportId': report.id, 'citizenId': uid, 'reasonType': reasonType,
      'reason': text, 'status': 'pending', 'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> watchCorrectionRequests(String reportId) =>
      _correctionReport(reportId).collection('correctionRequests')
          .orderBy('createdAt', descending: true).snapshots().map((s) => s.docs);
}
