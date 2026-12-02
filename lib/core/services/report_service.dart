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

  Future<List<ReportModel>> getEmployeeReports(String municipalityId) async {
    final snapshot = await _reportsCollection
        .where('municipalityId', isEqualTo: municipalityId)
        .get();

    return snapshot.docs
        .map((document) => ReportModel.fromFirestore(document))
        .toList();
  }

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

    await _reportsCollection.doc(reportId).update({
      'status': status,
      timestampField: FieldValue.serverTimestamp(),
    });
  }

  Future<void> confirmComplaintResolution({
    required String reportId,
  }) async {
    if (reportId.trim().isEmpty) {
      throw ArgumentError('Report ID cannot be empty.');
    }

    await _reportsCollection.doc(reportId).update({
      'citizenConfirmedAt': FieldValue.serverTimestamp(),
    });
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
}